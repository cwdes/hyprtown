extends RefCounted
## The Mailman's Mail tab, and the tidy-up card in Approvals. Everything shown comes from the Agora server's
## mail desk (sidecar/agora_sidecar/mail.py) as scripts/sidecar_client.gd last heard it; nothing here guesses. The
## made-up mailbox of the offline test model says so wherever it appears.
##
##   The tab: MailPane > Scroll > column [MailStatus, SampleChip?, SetUp? (AddressField, SaveAddress,
##            KeychainCommand, CheckNow), Counts, Important (Important_<uid> rows | NoImportant), PublicRecords
##            (SaveOff?, Case_<id> rows with Status, NextStep, Delivery_<uid> with File rows, Track_<id> | NoCases;
##            scripts/foia.gd), Lists (List_<key>
##            rows, Leave_<key> toggles for one-click lists), MailActions [ProposeTidy | ReviewTidy, CheckNow],
##            LastTidy?, ReadOnly]
##   Approvals: tidy_card() fills a mail.tidy request's card with exactly what would be archived and left.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
const Foia = preload("res://scripts/foia.gd")
## Whose desk this is; the tab appears on contractors the charter grants mail.read.
const OWNER := "correspondent"
const CAPABILITY := "mail.read"

var ui: CanvasLayer
## The tab's column while the page is open, and whose page it is.
var box: VBoxContainer
var owner := ""
## Lists the user picked to leave, by key, while the page is open; they go with Propose a tidy-up.
var picked := {}
## The address being typed, kept across redraws.
var draft_address := ""
## Important messages already reported as seen, so each is sent once.
var reported := {}

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.mail_changed.connect(on_mail)

## Opens the mail where it lives: the Mail tab of the Mailman's page.
func show_mail() -> void:
	ui.show_contractor(OWNER, "mail")

func has_mail(contractor_id: String) -> bool:
	return ui.sidecar.charter_record(contractor_id).get("grants", {}).has(CAPABILITY)

## "Mail", or "Mail · 2" while two important messages that just arrived are unseen.
func tab_label(_contractor_id: String) -> String:
	var unseen := fresh_unseen().size()
	return "Mail" if unseen == 0 else "Mail · %d" % unseen

func fresh_unseen() -> Array:
	return ui.sidecar.mail.get("important", []).filter(func(item): return item.get("fresh", false) and not item.get("seen", false))

func build_tab(parent: Control, contractor_id: String) -> Control:
	box = ui.contractor_page.pane_column(parent, "MailPane")
	owner = contractor_id
	picked = {}
	fill()
	return box.get_parent().get_parent()

func on_screen() -> bool:
	return is_instance_valid(box) and ui.current_view == "contractor" and ui.content.is_ancestor_of(box)

## The tab came into view: the important mail on it has now been seen (couriers stop bringing it).
func shown() -> void:
	var uids := []
	for item in ui.sidecar.mail.get("important", []):
		var uid := int(item.get("uid", 0))
		if not item.get("seen", false) and not reported.has(uid):
			reported[uid] = true
			uids.append(uid)
	if not uids.is_empty():
		ui.sidecar.mail_seen(uids)

## The desk changed (or refused something this world asked: the notice says why).
func on_mail(mail: Dictionary) -> void:
	var notice := str(mail.get("notice", ""))
	if notice != "":
		ui.toast(notice)
	if not on_screen():
		return
	fill()
	var tab := ui.content.find_child("TabMail", true, false) as Button
	if tab:
		tab.text = tab_label(owner)
	if ui.contractor_page.tab == "mail":
		shown()

# ---- the tab -------------------------------------------------------------------------------------------------

func fill() -> void:
	if not on_screen():
		return
	var field := box.find_child("AddressField", true, false) as LineEdit
	var typing := field != null and field.has_focus()
	clear(box)
	var mail: Dictionary = ui.sidecar.mail
	var status: Dictionary = mail.get("status", {})
	var state := str(status.get("state", ""))
	var offline: bool = not ui.sidecar.is_ready()
	if offline:
		if mail.get("counts", {}).is_empty():
			ui.not_connected(box, "Your mail desk is kept by %s, which isn't running. Start it to see your inbox." % Records.HELPER)
			return
		Kit.status_line(box, "%s isn't running: showing your mail as last seen." % Records.HELPER, Tokens.OFFLINE).name = "MailStatus"
	else:
		status_line(status, state)
	for note in status.get("notes", []):
		Kit.status_line(box, str(note), Tokens.NEEDS_YOU, "Caption").name = "ConfigNote"
	if not offline and state in ["not_set_up", "no_password"]:
		set_up(status, state)
		if typing:
			var again := box.find_child("AddressField", true, false) as LineEdit
			if again:
				again.grab_focus()
				again.caret_column = again.text.length()
		return
	if not offline and state == "off":
		return
	if not offline and state == "failed" and str(status.get("kind", "")) == "refused":
		new_password(status)
	# Counts and lists only for an inbox that has been read: an account never read has nothing to count yet.
	if not offline and (str(status.get("checked_at", "")) == "" or mail.get("counts", {}).is_empty()):
		if state in ["ready", "failed"] and str(status.get("kind", "")) != "refused":
			var check := Kit.button(box, "Check now", Callable(), "Small")
			check.name = "CheckNow"
			check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			check.pressed.connect(check_now.bind(check))
		return
	if status.get("sample", false):
		var chips := Kit.row(box, Tokens.CHIP_GAP)
		chips.name = "SampleChip"
		Kit.chip(chips, "Sample mailbox from the offline test model", Tokens.OFFLINE,
			"Made-up mail, sorted by plain rules. Nothing here is real and nothing leaves this computer.")
	counts(mail)
	important(mail)
	public_records(mail)
	lists(mail)
	if not offline:
		actions(mail, state)
	last_tidy(mail)
	footer(mail, status)

## Where the desk stands, in one line: connected and when it last read, reading, failed and why, or off.
func status_line(status: Dictionary, state: String) -> void:
	var address := str(status.get("address", ""))
	var detail := str(status.get("detail", ""))
	var line: HBoxContainer
	match state:
		"ready":
			var checked := str(status.get("checked_at", ""))
			if checked == "":
				line = Kit.status_line(box, "Set up for %s · not read yet" % address, Tokens.INFO, "Callout", Tokens.PRIMARY)
			else:
				line = Kit.status_line(box, "Connected to %s · read %s · every %d min" % [address,
					Records.format_time(checked), int(status.get("every_minutes", 15))], Tokens.SUCCESS, "Callout", Tokens.PRIMARY)
		"checking", "tidying":
			line = Kit.status_line(box, detail, Tokens.INFO, "Callout", Tokens.PRIMARY)
		"failed":
			var read := str(status.get("checked_at", ""))
			var since := " Showing your mail as read %s." % Records.format_time(read) if read != "" else ""
			line = Kit.status_line(box, "The last check failed: " + detail + since, Tokens.FAILED, "Callout", Tokens.chip_text(Tokens.FAILED))
		"no_password":
			line = Kit.status_line(box, "Waiting for the app password in your %s" % keyring(status), Tokens.NEEDS_YOU, "Callout", Tokens.PRIMARY)
		"off":
			line = Kit.status_line(box, detail, Tokens.OFFLINE)
		_:
			return
	line.name = "MailStatus"

## How to connect Gmail: the exact steps, the address (written to mail.json by the server), and the command that
## puts the app password in the user's keyring, which only the user runs, in a terminal.
func set_up(status: Dictionary, state: String) -> void:
	var card := Kit.card(box)
	card.get_parent().name = "SetUp"
	Kit.label(card, "Connect your Gmail" if state == "not_set_up" else "One step left", "Subhead")
	Kit.paragraph(card, "The Mailman can sort your Gmail into important, can wait and promotions, tell Genesis when something important arrives, and write you a daily summary. It reads only, and it never sees your password.", "Callout")
	step(card, "1. Turn on 2-Step Verification for your Google account (myaccount.google.com/security).")
	step(card, "2. Create an app password named Hyprtown at myaccount.google.com/apppasswords. Google shows 16 letters.")
	step(card, "3. Your Gmail address, saved in %s:" % str(status.get("config", "~/.agent-agora/mail.json")))
	var line := Kit.row(card, 8)
	var field := LineEdit.new()
	field.name = "AddressField"
	field.placeholder_text = "you@gmail.com"
	var address := str(status.get("address", ""))
	field.text = draft_address if draft_address != "" else address
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.accessibility_name = "Your Gmail address"
	field.text_changed.connect(func(text: String): draft_address = text)
	line.add_child(field)
	var save := Kit.button(line, "Save", Callable(), "Small")
	save.name = "SaveAddress"
	save.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	save.pressed.connect(save_address.bind(field, save))
	field.text_submitted.connect(func(_text: String): save_address(field, save))
	step(card, "4. In a terminal (never in chat or a file), store the app password in your %s. It asks for the password; paste the 16 letters:" % keyring(status))
	keychain_command(card, str(status.get("command", "security add-generic-password -s agora-gmail -a you@gmail.com -w")), keyring(status))
	step(card, "5. Then read your inbox:")
	var check := Kit.button(card, "Check now", Callable(), "Small")
	check.name = "CheckNow"
	check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	check.disabled = address == "" or not ui.sidecar.is_ready()
	check.pressed.connect(check_now.bind(check))
	Kit.paragraph(card, "Nothing is read until all of this is done. The Hyprtown server reads the password from your %s only to sign in to Gmail; tidy-ups wait for your approval and never delete anything." % keyring(status), "Caption")
	if status.get("sample", false):
		Kit.status_line(card, "This is the offline test model: its mailbox is made up and only you@example.com reaches it. Nothing here reaches Gmail or your %s." % keyring(status), Tokens.OFFLINE, "Caption").name = "SampleNote"

## Gmail refused the password in the keyring: how to replace it. Reading stays paused until the user acts, so Gmail
## isn't asked again and again with a password it refuses.
func new_password(status: Dictionary) -> void:
	var card := Kit.card(box)
	card.get_parent().name = "NewPassword"
	Kit.label(card, "Store a new app password", "Subhead")
	Kit.paragraph(card, "Create a new app password at myaccount.google.com/apppasswords, then replace the old one in a terminal (never in chat or a file). It asks for the password; paste the 16 letters:", "Callout", Tokens.PRIMARY)
	keychain_command(card, str(status.get("replace_command", "")), keyring(status))
	var check := Kit.button(card, "Check now", Callable(), "Small")
	check.name = "CheckNow"
	check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	check.disabled = not ui.sidecar.is_ready()
	check.pressed.connect(check_now.bind(check))
	Kit.paragraph(card, "Reading is paused until you choose Check now, so Gmail isn't asked again with a password it refuses.", "Caption")

## Where the server keeps the app password, as the user calls it: "Keychain" on macOS, "keyring" on Linux.
func keyring(status: Dictionary) -> String:
	return str(status.get("keyring", "Keychain"))

## The keyring command as a selectable chip that wraps, and a button that copies it (never a password).
func keychain_command(card: VBoxContainer, words: String, place: String) -> void:
	var command := Kit.code_chip(card, words)
	command.name = "KeychainCommand"
	# A long address wraps rather than running off the card; copying takes the one line.
	(command.get_child(0) as RichTextLabel).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var copy := Kit.button(card, "Copy the command", func():
		DisplayServer.clipboard_set(words)
		ui.toast("Copied. Paste it into a terminal; it asks for the app password."), "Small")
	copy.name = "CopyCommand"
	copy.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	copy.tooltip_text = "Copies the command, not any password: the %s asks for that in your terminal." % place

func step(card: VBoxContainer, text: String) -> void:
	Kit.paragraph(card, text, "Callout", Tokens.PRIMARY)

## How the inbox's last week sorts out, led by the one number the sky display shows too: "5 to read" is important plus
## can wait (usability fix 8), so every place that counts your mail says the same number with the same meaning.
func counts(mail: Dictionary) -> void:
	var tally: Dictionary = mail.get("counts", {})
	var lead := Kit.label(box, to_read_text(tally), "Headline")
	lead.name = "ToRead"
	lead.tooltip_text = "Important plus can wait, in your inbox from the last %d days. Promotions aren't counted." % int(mail.get("window_days", 7))
	var line := Kit.flow(box)
	line.name = "Counts"
	Kit.chip(line, "%d important" % int(tally.get("important", 0)), Tokens.NEEDS_YOU)
	Kit.chip(line, "%d can wait" % int(tally.get("later", 0)), Tokens.INK)
	Kit.chip(line, "%d promotions" % int(tally.get("promotions", 0)), Tokens.OFFLINE)
	if int(tally.get("unsorted", 0)) > 0:
		Kit.chip(line, "%d not sorted yet" % int(tally["unsorted"]), Tokens.OFFLINE, "Sorted at the next check.")
	var span := Kit.label(line, "In your inbox, last %d days" % int(mail.get("window_days", 7)), "Caption", Tokens.SECONDARY)
	span.size_flags_vertical = Control.SIZE_SHRINK_CENTER

## "5 to read": the same number as the sky display's (scripts/nordic/sky_display.gd mail_view()).
static func to_read_text(tally: Dictionary) -> String:
	return "%d to read" % (maxi(0, int(tally.get("important", 0))) + maxi(0, int(tally.get("later", 0))))

## The important messages: who, what, when and why the Mailman thinks so.
func important(mail: Dictionary) -> void:
	var card := Kit.card(box)
	card.get_parent().name = "Important"
	Kit.label(card, "Important", "Subhead")
	var items: Array = mail.get("important", [])
	if items.is_empty():
		Kit.paragraph(card, "Nothing important in the last %d days." % int(mail.get("window_days", 7)), "Callout").name = "NoImportant"
		return
	for item in items:
		var row := Kit.row(card, 10)
		row.name = "Important_%d" % int(item.get("uid", 0))
		var mark := Control.new()
		mark.custom_minimum_size = Vector2(8, 8)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(mark)
		if item.get("fresh", false) and not item.get("seen", false):
			Kit.status_dot(mark, Tokens.INFO, 8).position = Vector2(0, 6)
		var words := Kit.column(row, 1)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var top := Kit.row(words, 8)
		var sender := Kit.label(top, str(item.get("from", "")), "Label")
		sender.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sender.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sender.tooltip_text = str(item.get("address", ""))
		Kit.label(top, Records.format_time(str(item.get("received_at", ""))), "Caption", Tokens.TERTIARY)
		Kit.paragraph(words, str(item.get("subject", "")), "Body", Tokens.PRIMARY)
		if str(item.get("reason", "")) != "":
			Kit.paragraph(words, str(item["reason"]), "Caption")

## Public records (DECISIONS 145): the requests the Mailman follows from your mail, one row per case: the agency and its
## reference as its emails write them, the status and next step in fixed words, and a delivery's files saved for the
## Project Lab (name, size, the hash under Details). An agency you don't track says so, with Track; saving off says why.
## Nothing here opens a file, replies or pays.
func public_records(mail: Dictionary) -> void:
	var report := Foia.view(mail, ui.sidecar.is_ready())
	if report["state"] != "on":
		return
	var cases: Array = report["cases"]
	var card := Kit.card(box)
	card.get_parent().name = "PublicRecords"
	var head := Kit.row(card, 8)
	var title := Kit.label(head, "Public records", "Subhead")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not cases.is_empty():
		Kit.label(head, "%d request%s" % [cases.size(), "" if cases.size() == 1 else "s"], "Callout", Tokens.SECONDARY)
	if str(report["failure"]) != "":
		Kit.status_line(card, "Couldn't file new public-records mail just now: " + str(report["failure"]), Tokens.FAILED, "Caption").name = "CasesFailed"
	if cases.is_empty():
		Kit.paragraph(card, "No public-records requests found in your mail yet. When an agency writes about a request you made (a confirmation, a fee, a question, the records), the Mailman files it here.", "Callout").name = "NoCases"
		return
	if not report["save_on"]:
		Kit.paragraph(card, "Records that arrive aren't saved for the Project Lab: %s" % str(report["save_detail"]), "Caption", Tokens.TERTIARY).name = "SaveOff"
	for item in cases:
		var row := Kit.column(card, 2)
		row.name = "Case_%s" % str(item.get("id", ""))
		var top := Kit.row(row, 8)
		var agency := Kit.label(top, str(item.get("agency", "")), "Label")
		agency.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		agency.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var tone := str(Foia.STATUS_TONES.get(str(item.get("status", "")), ""))
		var color: Color = {"needs_you": Tokens.NEEDS_YOU, "failed": Tokens.FAILED, "success": Tokens.SUCCESS,
			"quiet": Tokens.OFFLINE}.get(tone, Tokens.INFO)
		Kit.chip(top, Foia.headline(item), color, "Its status, from the latest email about it.").name = "Status"
		Kit.paragraph(row, str(item.get("next_step", "")), "Caption", Tokens.SECONDARY).name = "NextStep"
		if str(item.get("updated_at", "")) != "":
			Kit.paragraph(row, "Last heard %s" % Records.format_time(str(item["updated_at"])), "Caption", Tokens.TERTIARY)
		elif str(item.get("tracked_by", "")) == "note":
			Kit.paragraph(row, "From your note to the Mailman; no reply yet.", "Caption", Tokens.TERTIARY)
		for delivery in item.get("deliveries", []):
			var line := Kit.column(row, 1)
			line.name = "Delivery_%d" % int(delivery.get("uid", 0))
			var state := str(delivery.get("state", ""))
			Kit.status_line(line, "%s%s" % [Foia.DELIVERY_WORDS.get(state, state),
				(": " + str(delivery["detail"])) if str(delivery.get("detail", "")) != "" else ""],
				Tokens.SUCCESS if state == "saved" else Tokens.NEEDS_YOU, "Caption")
			for file in delivery.get("files", []):
				var entry := Kit.row(line, 8)
				entry.name = "File"
				var file_name := Kit.label(entry, str(file.get("name", "")), "Caption", Tokens.PRIMARY)
				file_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				file_name.tooltip_text = "sha256 %s" % str(file.get("sha256", ""))
				Kit.label(entry, Foia.size_text(int(file.get("size", 0))), "Caption", Tokens.TERTIARY)
			for refused in delivery.get("refused", []).slice(0, 3):
				Kit.paragraph(line, "Not saved: %s — %s" % [str(refused.get("name", "")), str(refused.get("why", ""))], "Caption", Tokens.TERTIARY)
		if not bool(item.get("tracked", false)) and ui.sidecar.is_ready():
			var track := Kit.button(row, "Track", Callable(), "Small")
			track.name = "Track_%s" % str(item.get("id", ""))
			track.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			track.tooltip_text = "This agency's first email only claims to send records. Track it if the request is yours: the Mailman may then save its records for the Lab."
			var case_id := str(item.get("id", ""))
			track.pressed.connect(func():
				if ui.sidecar.foia_track(case_id):
					track.disabled = true)
		var exact := details(row)
		for event in item.get("events", []):
			Kit.paragraph(exact, "%s · “%s” · %s · message #%d" % [Records.format_time(str(event.get("at", ""))),
				str(event.get("subject", "")), str(event.get("address", "")), int(event.get("uid", 0))], "Caption")
		for delivery in item.get("deliveries", []):
			for file in delivery.get("files", []):
				Kit.paragraph(exact, "%s · sha256 %s · ~/.agent-agora/drops/lab/%s" % [str(file.get("name", "")),
					str(file.get("sha256", "")), str(file.get("path", ""))], "Caption")
	Kit.paragraph(card, "The Mailman never opens, runs or unpacks a file, never signs in to a portal, and never replies or pays. Saved records stay on this computer for the Project Lab.", "Caption").name = "RecordsNote"

## A quiet "Details" button and the folded column of exact facts it shows (as the Approvals cards do).
func details(parent: Control) -> VBoxContainer:
	var toggle := Kit.button(parent, "Details", Callable(), "InlineQuiet")
	toggle.name = "Details"
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var column := Kit.column(parent, 4)
	column.name = "Exact"
	column.visible = false
	toggle.pressed.connect(func():
		column.visible = not column.visible
		toggle.text = "Hide details" if column.visible else "Details")
	return column

## The mailing lists in the inbox: one-click ones can be picked to leave; email-only ones say what to do instead.
func lists(mail: Dictionary) -> void:
	var entries: Array = mail.get("lists", [])
	if entries.is_empty():
		return
	var card := Kit.card(box)
	card.get_parent().name = "Lists"
	Kit.label(card, "Mailing lists", "Subhead")
	Kit.paragraph(card, "Pick the ones to leave. They go into the tidy-up you approve; nothing is sent before.", "Caption")
	for entry in entries:
		var key := str(entry.get("key", ""))
		var row := Kit.row(card, 10)
		row.name = "List_" + key.validate_node_name()
		var words := Kit.column(row, 1)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Kit.label(words, str(entry.get("name", key)), "Label").text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var count := int(entry.get("count", 0))
		var about := "%d message%s this week" % [count, "" if count == 1 else "s"]
		if str(entry.get("one_click", "")) != "":
			about += " · one-click unsubscribe via " + str(entry.get("host", ""))
			Kit.label(words, about, "Caption", Tokens.SECONDARY).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			var leave := Kit.button(row, "", Callable(), "Small")
			leave.name = "Leave_" + key.validate_node_name()
			leave.toggle_mode = true
			leave.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			leave.button_pressed = picked.has(key)
			leave.text = "✓ Leaving" if picked.has(key) else "Leave"
			leave.tooltip_text = "Adds this list to the tidy-up you propose. Leaving it is a one-click request, sent only once you approve."
			leave.toggled.connect(pick.bind(key, leave))
		elif str(entry.get("mailto", "")) != "":
			Kit.label(words, about + " · email-only unsubscribe: you'd send it yourself", "Caption", Tokens.SECONDARY).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			Kit.chip(row, "Email only", Tokens.OFFLINE, str(entry["mailto"]).trim_prefix("mailto:")).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		else:
			Kit.label(words, about + " · no unsubscribe offered", "Caption", Tokens.SECONDARY)

func pick(on: bool, key: String, button: Button) -> void:
	if on:
		picked[key] = true
	else:
		picked.erase(key)
	button.text = "✓ Leaving" if on else "Leave"

## Propose a tidy-up (or see the one waiting), and read the inbox now.
func actions(mail: Dictionary, state: String) -> void:
	var line := Kit.row(box, 8)
	line.name = "MailActions"
	var pending := str(mail.get("tidy", {}).get("pending", ""))
	if pending != "":
		Kit.button(line, "Review the tidy-up", ui.show_approvals.bind(true, pending), "Primary").name = "ReviewTidy"
	else:
		var propose := Kit.button(line, "Propose a tidy-up", Callable(), "Primary")
		propose.name = "ProposeTidy"
		var nothing: bool = int(mail.get("promotions_in_inbox", 0)) == 0 and mail.get("lists", []).filter(
			func(entry): return str(entry.get("one_click", "")) != "").is_empty()
		propose.disabled = not ui.sidecar.is_ready() or state in ["checking", "tidying"] or nothing
		propose.pressed.connect(propose_tidy.bind(propose))
	# A full capsule, as tall as the primary action beside it: buttons in a row share a height.
	var check := Kit.button(line, "Check now", Callable())
	check.name = "CheckNow"
	check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check.disabled = not ui.sidecar.is_ready() or state in ["checking", "tidying"]
	check.pressed.connect(check_now.bind(check))
	var promotions := int(mail.get("promotions_in_inbox", 0))
	var words := "A tidy-up is waiting for your approval in Work."
	var leavable: bool = not mail.get("lists", []).filter(func(entry): return str(entry.get("one_click", "")) != "").is_empty()
	if pending == "" and promotions == 0 and not leavable:
		words = "Nothing to tidy right now: no promotions in your inbox and no list to leave."
	elif pending == "" and promotions == 0:
		words = "No promotions in your inbox to archive. Pick lists to leave, and the Mailman drafts a tidy-up for you to approve."
	elif pending == "":
		words = "The Mailman drafts it: the %d promotion%s in your inbox to archive (they stay in All Mail) and the lists you picked to leave. Nothing changes until you approve it." % [promotions, "" if promotions == 1 else "s"]
	Kit.paragraph(box, words, "Caption").name = "TidyNote"

## What the last approved tidy-up did, as the server recorded it.
func last_tidy(mail: Dictionary) -> void:
	var last: Dictionary = mail.get("tidy", {}).get("last", {})
	if str(last.get("summary", "")) == "":
		return
	var tone: Color = {"done": Tokens.SUCCESS, "partial": Tokens.NEEDS_YOU}.get(str(last.get("state", "")), Tokens.FAILED)
	Kit.status_line(box, "Last tidy-up, %s: %s" % [Records.format_time(str(last.get("at", ""))), last["summary"]], tone, "Caption").name = "LastTidy"

## Read-only, said plainly, and what sorting cost today.
func footer(mail: Dictionary, status: Dictionary) -> void:
	var words := "Reading is read-only: the inbox is opened with EXAMINE and nothing is marked read. Tidy-ups archive only what you approve and never delete."
	if status.get("sample", false):
		words += " This sample is sorted by plain rules; no model runs."
	else:
		var spent: Dictionary = mail.get("spend_today", {})
		if int(spent.get("calls", 0)) > 0:
			words += " Sorting today: about $%.3f (%d calls to %s)." % [float(spent.get("usd", 0.0)), int(spent["calls"]), str(spent.get("model", ""))]
	Kit.paragraph(box, words, "Caption").name = "ReadOnly"

# ---- the user's clicks ---------------------------------------------------------------------------------------

func save_address(field: LineEdit, button: Button) -> void:
	var address := field.text.strip_edges()
	if address == "":
		ui.toast("Type your Gmail address first.")
		return
	if not ui.sidecar.save_mail_address(address):
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	draft_address = ""
	button.disabled = true
	button.text = "Saving…"

func check_now(button: Button) -> void:
	if not ui.sidecar.check_mail():
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	button.disabled = true
	button.text = "Checking…"

## The Mailman drafts the batch on the server; it arrives in Approvals for the user's decision.
func propose_tidy(button: Button) -> void:
	if not ui.sidecar.propose_tidy(picked.keys()):
		ui.toast("Not sent: the Hyprtown server is offline.")
		return
	button.disabled = true
	button.text = "Asking the Mailman…"

# ---- the request in Approvals ---------------------------------------------------------------------------------

## A mail.tidy request: exactly which messages would be archived and which lists left, and that nothing is deleted.
## `page` is the Approvals page, whose card parts (who asks, the decision) this shares.
func tidy_card(card: VBoxContainer, item: Dictionary, who: String, page) -> void:
	var payload: Dictionary = item.get("payload", {})
	var archive: Array = payload.get("archive", [])
	var leaving: Array = payload.get("unsubscribe", [])
	var manual: Array = payload.get("manual", [])
	page.top_line(card, item, "%s asks to tidy your inbox" % who)
	var parts := PackedStringArray()
	if not archive.is_empty():
		parts.append("Archive %d message%s" % [archive.size(), "" if archive.size() == 1 else "s"])
	if not leaving.is_empty():
		parts.append("leave %d list%s" % [leaving.size(), "" if leaving.size() == 1 else "s"])
	page.title(card, " · ".join(parts))
	page.waiting_reason(card, item)
	if str(payload.get("note", "")) != "":
		Kit.paragraph(card, str(payload["note"]), "Body", Tokens.PRIMARY).name = "Note"
	var facts := Kit.flow(card)
	facts.name = "Facts"
	Kit.chip(facts, "Never deletes", Tokens.SUCCESS, "Archived mail leaves the inbox and stays in All Mail. Nothing goes to Trash.")
	Kit.chip(facts, str(payload.get("account", "")), Tokens.INK, "The Gmail account this tidy-up is for.")
	if payload.get("sample", false):
		Kit.chip(facts, "Sample mailbox (offline test model)", Tokens.OFFLINE, "Made-up mail: nothing here is real.")
	if not archive.is_empty():
		Kit.label(card, "Archive: these leave the inbox and stay in All Mail", "Caption", Tokens.SECONDARY)
		var list := Kit.card(card, "Surface")
		list.get_parent().name = "Archive"
		for entry in archive:
			var line := Kit.row(list, 8)
			var words := Kit.paragraph(line, "%s — %s" % [entry.get("from", ""), entry.get("subject", "")], "Body", Tokens.PRIMARY)
			words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if str(entry.get("category", "")) == "important":
				Kit.chip(line, "Important", Tokens.NEEDS_YOU, "The Mailman sorted this one as important.").size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			Kit.label(line, Records.format_time(str(entry.get("received_at", ""))), "Caption", Tokens.TERTIARY).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if not leaving.is_empty():
		Kit.label(card, "Leave: one one-click unsubscribe request to each", "Caption", Tokens.SECONDARY)
		var list := Kit.card(card, "Surface")
		list.get_parent().name = "Leave"
		for entry in leaving:
			Kit.paragraph(list, "%s · %d message%s this week · a request to %s" % [entry.get("name", ""), int(entry.get("count", 0)),
				"" if int(entry.get("count", 0)) == 1 else "s", entry.get("host", "")], "Body", Tokens.PRIMARY)
	if not manual.is_empty():
		var names := PackedStringArray()
		for entry in manual:
			names.append("%s (%s)" % [entry.get("name", ""), str(entry.get("mailto", "")).trim_prefix("mailto:").get_slice("?", 0)])
		Kit.paragraph(card, "Lists that can only be left by email, which you'd send yourself: " + ", ".join(names) + ".", "Callout").name = "Manual"
	page.explanation(card, "Approving archives exactly these messages and sends exactly these one-click requests, nothing else; each result is recorded here. Nothing is deleted and no email is sent. Rejecting changes nothing.")
	page.decision_row(card, item, "Approve and tidy")

## Takes a container's children out now (so the tree and tests see only the new ones) and frees them.
static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
