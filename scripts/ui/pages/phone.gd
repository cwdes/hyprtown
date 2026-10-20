extends RefCounted
## The Phone section of About: Genesis messaging your phone on Telegram while you're away from the world, and your
## Approve and Reject presses coming back (sidecar/agora_sidecar/relay.py). It shows only what the Agora server
## reports: whether a bot is set up, the pairing code while pairing, who is paired, the last message and the
## settings. Its buttons are requests to the server, and the section changes when the server's next report says so.
## A decision made on the phone while the world is open says so in a toast; the approvals history keeps it.
##   Phone > PhoneStatus, [PairingCode, PairSteps | SetupSteps], LastMessage, PhoneProblem, PairNote,
##           PhoneActions [PairPhone | CancelPairing | SendTest, Unpair], PhoneSettings [AwayAfter, QuietHours,
##           MorningBrief, BriefNote]
const Tokens = preload("res://scripts/ui/tokens.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Records = preload("res://scripts/ui/records.gd")
## Who decided, when it was the phone (relay.py's PHONE).
const PHONE := "you (phone)"
## The "away after" choices in minutes, and the quiet-hours presets ({} is off). The server takes any value in range.
const AWAY_CHOICES := [5, 10, 15, 30, 60]
const QUIET_CHOICES := [{}, {"start": "22:00", "end": "07:00"}, {"start": "23:00", "end": "08:00"}]
## The morning brief's preset times, and why a day's brief didn't go (brief.py's skip reasons).
const BRIEF_TIMES := ["07:00", "08:00", "09:00"]
const BRIEF_SKIPPED := {"late": "The last one was skipped: its time passed before it could go (the computer asleep, the Hyprtown server off, Telegram out of reach, or the time set after it).",
	"quiet": "The last one was skipped: quiet hours lasted past its time.",
	"unpaired": "The last one was skipped: no phone was paired.",
	"off": "The last one was skipped: Genesis may not message your phone."}
const STORE_TOKEN := "security add-generic-password -s agora-telegram-bot -a agora -w"

var ui: CanvasLayer
var holder: VBoxContainer
## Decisions already seen since connecting, so only a new one from the phone is news.
var seen_decisions := {}
var seen_any := false

func setup(owner_ui: CanvasLayer) -> void:
	ui = owner_ui
	ui.sidecar.phone_changed.connect(func(_phone: Dictionary): refresh())
	ui.sidecar.approvals_changed.connect(on_approvals)
	ui.sidecar.state_changed.connect(func(state: String, _detail: String):
		if state != "ready":
			seen_any = false)

## Adds the section to About's column.
func build(parent: Node) -> void:
	holder = Kit.column(parent, 8)
	holder.name = "Phone"
	fill()

## The server's report changed while About is open: the section follows, in place.
func refresh() -> void:
	if ui.current_view != "about" or not is_instance_valid(holder):
		return
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	fill()

func fill() -> void:
	var heading := Kit.column(holder, 4)
	Kit.label(heading, "Phone", "Subhead")
	var phone: Dictionary = ui.sidecar.phone
	if not ui.sidecar.is_ready():
		Kit.paragraph(heading, "Genesis can message your phone only while the Hyprtown server runs, and it is offline.")
		return
	if phone.is_empty():
		Kit.paragraph(heading, "This Hyprtown server doesn't message phones.")
		return
	var settings: Dictionary = phone.get("settings", {})
	Kit.paragraph(heading, "When something needs you and you've been away from the world for %d minutes, Genesis messages your phone on Telegram, and you can approve or reject there, merges included. It sends who asks for what, budgets and results, with anything a model wrote marked as such; never your other conversations, code or files. You can text Genesis there too: it answers as itself, through Telegram's servers, within a daily cap, and while you text, what needs you goes to your phone even with the world open." % int(settings.get("away_after_minutes", 10)))
	if phone.get("sample", false):
		Kit.chip(Kit.flow(holder), "Offline test phone", Tokens.OFFLINE,
			"The offline test model: messages go to a stand-in phone on this computer, never to Telegram.")
	var state := str(phone.get("state", ""))
	match state:
		"paired":
			paired(phone)
		"pairing":
			pairing(phone)
		"off":
			off(phone)
		_:
			unpaired(phone, state)
	if state != "off":
		settings_rows(settings)

# ---- states -------------------------------------------------------------------------------------------------------

func paired(phone: Dictionary) -> void:
	var chat: Dictionary = phone.get("chat", {})
	var who := str(chat.get("name", ""))
	var since := Records.format_time(str(chat.get("paired_at", "")))
	status(("Paired with %s on Telegram" % who if who != "" else "Paired with your Telegram") + (" · since " + since if since != "" else ""),
		Tokens.SUCCESS)
	var last: Dictionary = phone.get("last", {})
	if not last.is_empty():
		Kit.paragraph(holder, "Last message: %s · %s" % [Records.format_time(str(last.get("at", ""))), last.get("text", "")],
			"Callout").name = "LastMessage"
	var waiting := int(phone.get("open", 0))
	if waiting > 0:
		Kit.paragraph(holder, "%s on your phone: decide there or in Work, whichever comes first." % (
			"1 request is" if waiting == 1 else "%d requests are" % waiting), "Callout").name = "OnPhone"
	texting(phone.get("texting", {}))
	problem(phone)
	var actions := Kit.flow(holder, 8)
	actions.name = "PhoneActions"
	request_button(actions, "Send a test message", "SendTest", "test")
	request_button(actions, "Unpair", "Unpair", "unpair", "Ghost")

## Texting Genesis from the paired chat (phone_chat.py): on or off by its daily cap, today's spend, and whether the
## user is texting now (the phone-active window), as the server reports it.
func texting(info: Dictionary) -> void:
	if info.is_empty():
		return
	var text := "Texts with Genesis: off (its daily cap is $0; change it in Genesis' section)."
	if info.get("on", false):
		text = "Texts with Genesis today: $%.2f of $%.2f." % [float(info.get("spent_usd", 0.0)), float(info.get("cap_usd", 0.0))]
		var waiting := int(info.get("waiting", 0))
		if waiting > 0:
			text += " Answering %s." % ("your text" if waiting == 1 else "%d texts" % waiting)
		if info.get("active_until") != null:
			text += " You're texting: what needs you goes to your phone until %s or until you touch the world." % Records.format_time(str(info["active_until"])).trim_prefix("Today ")
	Kit.paragraph(holder, text, "Callout").name = "Texting"

func pairing(phone: Dictionary) -> void:
	var code_info: Dictionary = phone.get("pairing", {})
	var code := str(code_info.get("code", ""))
	status("Waiting for your phone", Tokens.NEEDS_YOU)
	if code == "":
		# Shown outside the game only (sidecar outside.py): on your desktop, where you confirmed the pairing.
		Kit.paragraph(holder, "The code is on your desktop, where you confirmed pairing: send it to your bot in Telegram. It isn't shown in the game, so nothing running here can pair a phone of its own.", "Callout", Tokens.PRIMARY).name = "CodeOutside"
		note(phone)
		problem(phone)
		var cancel_row := Kit.flow(holder, 8)
		cancel_row.name = "PhoneActions"
		request_button(cancel_row, "Cancel", "CancelPairing", "cancel", "Ghost")
		return
	var card := Kit.card(holder, "Surface")
	card.get_parent().name = "PairingCode"
	card.get_parent().size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var big := Kit.label(card, code, "Title")
	big.name = "Code"
	big.add_theme_font_size_override("font_size", 30)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.custom_minimum_size.x = 180
	var steps := Kit.column(holder, 6)
	steps.name = "PairSteps"
	var bot := str(phone.get("bot", ""))
	Kit.paragraph(steps, "1. In Telegram, open %s." % (bot if bot != "" else "your bot"), "Callout", Tokens.PRIMARY)
	var send := Kit.row(steps, 8)
	Kit.label(send, "2. Send it", "Callout", Tokens.PRIMARY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	Kit.code_chip(send, "/pair " + code)
	var until := Records.format_time(str(code_info.get("expires_at", ""))).trim_prefix("Today ")
	Kit.paragraph(steps, "The code works once, until %s. Only the chat that sends it can approve anything." % until, "Caption")
	note(phone)
	problem(phone)
	var actions := Kit.flow(holder, 8)
	actions.name = "PhoneActions"
	request_button(actions, "Cancel", "CancelPairing", "cancel", "Ghost")

func unpaired(phone: Dictionary, state: String) -> void:
	var bot := str(phone.get("bot", ""))
	if state in ["not_set_up", "error"]:
		status(str(phone.get("detail", "")), Tokens.FAILED if state == "error" else Tokens.OFFLINE)
	else:
		status("Not paired" + (" · %s is ready" % bot if bot != "" else ""), Tokens.OFFLINE)
	note(phone)
	problem(phone)
	if bot == "":
		setup_steps(phone)
	var actions := Kit.flow(holder, 8)
	actions.name = "PhoneActions"
	request_button(actions, "Pair your phone", "PairPhone", "pair")

func off(phone: Dictionary) -> void:
	status(str(phone.get("detail", "")), Tokens.OFFLINE)
	if phone.has("chat"):
		var actions := Kit.flow(holder, 8)
		actions.name = "PhoneActions"
		request_button(actions, "Unpair", "Unpair", "unpair", "Ghost")

## How to make a bot and keep its token in the user's keyring (the server says which, and the command), before the
## server has found one.
func setup_steps(phone: Dictionary) -> void:
	var steps := Kit.column(holder, 6)
	steps.name = "SetupSteps"
	Kit.paragraph(steps, "1. In Telegram, message @BotFather and send /newbot. It gives you the new bot's token.", "Callout", Tokens.PRIMARY)
	Kit.paragraph(steps, "2. In a terminal, keep the token in your %s. The command asks for it; don't paste it anywhere else:" % str(phone.get("keyring", "Keychain")), "Callout", Tokens.PRIMARY)
	Kit.code_chip(steps, str(phone.get("store_command", STORE_TOKEN)))
	Kit.paragraph(steps, "3. Press Pair your phone. The steps are also in SETUP.md.", "Callout", Tokens.PRIMARY)

# ---- settings -----------------------------------------------------------------------------------------------------

func settings_rows(settings: Dictionary) -> void:
	var box := Kit.column(holder, 8)
	box.name = "PhoneSettings"
	var away := int(settings.get("away_after_minutes", 10))
	var choices: Array = AWAY_CHOICES.duplicate()
	if not choices.has(away):
		choices.append(away)
		choices.sort()
	Kit.segmented(option(box, "Message my phone after I've been away"),
		PackedStringArray(choices.map(func(minutes): return "%d min" % minutes)), choices.find(away),
		func(index: int): send_settings({"away_after_minutes": choices[index]}),
		PackedStringArray(choices.map(func(minutes): return "Away%d" % minutes))).name = "AwayAfter"
	var presets: Array = QUIET_CHOICES.duplicate(true)
	var current := 0
	var quiet: Variant = settings.get("quiet_hours")
	if quiet is Dictionary and not quiet.is_empty():
		current = presets.find(quiet)
		if current < 0:
			presets.append(quiet)
			current = presets.size() - 1
	Kit.segmented(option(box, "Quiet hours"),
		PackedStringArray(presets.map(func(hours): return "Off" if hours.is_empty() else "%s–%s" % [hours["start"], hours["end"]])),
		current, func(index: int): send_settings({"quiet_hours": null if presets[index].is_empty() else presets[index]}),
		PackedStringArray(range(presets.size()).map(func(index): return "Quiet%d" % index))).name = "QuietHours"
	brief_row(box, settings)
	Kit.paragraph(box, "Urgent messages still come through in quiet hours. Telegram carries these messages, and bot chats aren't end-to-end encrypted.", "Caption")

## The morning brief (brief.py): off, or a time of day. The server keeps any HH:MM; a time set elsewhere is shown too.
func brief_row(box: Node, settings: Dictionary) -> void:
	var brief: Dictionary = settings.get("brief", {})
	var times: Array = BRIEF_TIMES.duplicate()
	var at := str(brief.get("at", "08:00"))
	if not times.has(at):
		times.append(at)
		times.sort()
	var current := 1 + times.find(at) if brief.get("on", true) else 0
	var labels := PackedStringArray(["Off"])
	var names := PackedStringArray(["BriefOff"])
	for time in times:
		labels.append(time)
		names.append("Brief" + str(time).replace(":", ""))
	Kit.segmented(option(box, "Morning brief"), labels, current,
		func(index: int): send_settings({"brief": {"on": false} if index == 0 else {"on": true, "at": times[index - 1]}}),
		names).name = "MorningBrief"
	var words := "Once a day, Genesis texts what waits for you, what the Mason did, today's important mail and what was spent: from the records, with no model call. In quiet hours it waits for their end."
	var state: Dictionary = ui.sidecar.phone.get("brief", {})
	var skipped := str(state.get("skipped", ""))
	if skipped != "":
		words += " " + BRIEF_SKIPPED.get(skipped, "The last one didn't go.")
	elif str(state.get("last_date", "")) != "":
		words += " Last sent on %s." % state["last_date"]
	Kit.paragraph(box, words, "Caption").name = "BriefNote"

## A setting's name and, after it, its control (under it, in a narrow docked window).
func option(parent: Node, title: String) -> HFlowContainer:
	var row := Kit.flow(parent, 8)
	row.add_theme_constant_override("h_separation", 12)
	var words := Kit.label(row, title, "Body")
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return row

func send_settings(change: Dictionary) -> void:
	if not ui.sidecar.phone_action("settings", change):
		ui.toast("Not saved: the Hyprtown server is offline.")

# ---- parts --------------------------------------------------------------------------------------------------------

func status(text: String, color: Color) -> void:
	Kit.status_line(holder, text, color, "Callout", Tokens.PRIMARY).name = "PhoneStatus"

func problem(phone: Dictionary) -> void:
	if str(phone.get("problem", "")) != "":
		Kit.status_line(holder, str(phone["problem"]), Tokens.FAILED, "Callout", Tokens.chip_text(Tokens.FAILED)).name = "PhoneProblem"

func note(phone: Dictionary) -> void:
	if str(phone.get("pair_note", "")) != "":
		Kit.paragraph(holder, str(phone["pair_note"]), "Callout", Tokens.chip_text(Tokens.NEEDS_YOU)).name = "PairNote"
	# Pairing is confirmed outside the game (sidecar outside.py): the server says how; the code never comes here.
	if str(phone.get("confirm_outside", "")) != "":
		Kit.status_line(holder, "Confirm on your desktop: " + str(phone["confirm_outside"]), Tokens.NEEDS_YOU).name = "ConfirmOutside"

## A request to the server. The button waits until the server's next report redraws the section; nothing here
## claims the request took effect.
func request_button(parent: Node, text: String, node_name: String, action: String, kind: String = "Small") -> Button:
	var button := Kit.button(parent, text, Callable(), kind)
	button.name = node_name
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(func():
		if ui.sidecar.phone_action(action):
			button.disabled = true
		else:
			ui.toast("Not sent: the Hyprtown server is offline."))
	return button

# ---- decisions from the phone -------------------------------------------------------------------------------------

## A decision the phone made while the world is open is said in a toast. What was decided before connecting is not
## news here (the approvals history shows it).
func on_approvals(approvals: Dictionary) -> void:
	if not ui.sidecar.is_ready():
		return
	for item in approvals.get("items", []):
		var id := str(item.get("id", ""))
		if item.get("status", "pending") == "pending" or seen_decisions.has(id):
			continue
		seen_decisions[id] = true
		if seen_any and str(item.get("decided_by", "")) == PHONE:
			var word: String = {"approved": "Approved", "rejected": "Rejected"}.get(str(item.get("status", "")), "Failed")
			ui.toast("%s from your phone: %s" % [word, item.get("summary", "")])
	seen_any = true
