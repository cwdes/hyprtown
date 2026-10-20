extends Node
## Public-records (FOIA) cases, as the world shows them (DECISIONS 145): the Mail tab's Public records card and the one
## line the owner gets when a records delivery is handed to the Project Lab both read the mail desk's `foia` report here
## (sidecar/agora_sidecar/foia.py and drops.py: each case's agency and reference from its emails' own words, its status
## and next step in fixed words, each saved file's name, size and hash). Nothing here guesses a value or touches a file.
##
## As a Node (the world adds one: `world.foia`), it shows each "handed to the Lab" line once through breakpoint delivery
## (scripts/breakpoints.gd, DECISIONS 118): a toast that waits for a pause, remembered in user://interface.cfg, never
## while the server is offline. The server sends these lines only when the watches' "come find me" (presence.py) isn't
## there to bring them.
##
##   const Foia = preload("res://scripts/foia.gd")
##   Foia.view(sidecar.mail, sidecar.is_ready())   # {state, detail, save_on, save_detail, cases, told, failure}
##   Foia.size_text(2048)                           # "2.0 KB"
const Settings = preload("res://scripts/ui/settings.gd")

const STATUS_TONES := {"needs_you": "needs_you", "fee": "needs_you", "denied": "failed", "partly_released": "needs_you",
	"delivered": "success", "closed": "quiet"}
const DELIVERY_WORDS := {"saved": "Saved for the Lab", "waiting_grant": "Waiting: saving isn't turned on",
	"not_tracked": "Not saved: you don't track this agency", "needs_you": "Fetch it yourself", "failed": "Couldn't save",
	"gone": "Gone from the inbox", "pending": "Saved at the next check"}

var world: Node
## Lines shown this session (their ids), besides those remembered in the settings.
var shown_ids := {}
## Lines raised, for the tests.
var said: Array[String] = []

## The mail desk's public-records report as the world shows it: {state: "on" | "off" | "unknown", detail, save_on,
## save_detail, cases, told, failure, stale}. "unknown" when the desk hasn't reported one.
static func view(mail: Dictionary, connected: bool) -> Dictionary:
	var report: Dictionary = mail.get("foia", {})
	if report.is_empty():
		return {"state": "unknown", "detail": "", "save_on": false, "save_detail": "", "cases": [], "told": [], "failure": "",
			"stale": not connected}
	var save: Dictionary = report.get("save", {})
	return {"state": str(report.get("state", "off")), "detail": str(report.get("detail", "")),
		"save_on": str(save.get("state", "off")) == "on", "save_detail": str(save.get("detail", "")),
		"cases": report.get("cases", []), "told": report.get("told", []), "failure": str(report.get("failure", "")),
		"stale": not connected}

## "512 B", "2.0 KB", "3.4 MB": a saved file's size.
static func size_text(size: int) -> String:
	if size < 1024:
		return "%d B" % size
	if size < 1024 * 1024:
		return "%.1f KB" % (size / 1024.0)
	return "%.1f MB" % (size / 1048576.0)

## "Records delivered · 2026-PRR-117": the status's fixed words and the reference as the agency wrote it.
static func headline(case: Dictionary) -> String:
	var words := str(case.get("status_words", ""))
	var ref := str(case.get("reference", ""))
	return words if ref == "" else "%s · %s" % [words, ref]

# ---- the "handed to the Lab" line --------------------------------------------------------------------------------------

func setup(owner_world: Node) -> void:
	world = owner_world
	world.sidecar.mail_changed.connect(func(_mail: Dictionary): tell())

## Each line the server holds for the owner, once: a toast that waits for a pause, with Mail → to see the case.
func tell() -> void:
	if not world.sidecar.is_ready():
		return
	var report := view(world.sidecar.mail, true)
	if report["state"] == "unknown":
		return
	var config: ConfigFile = Settings.config()
	var changed := false
	for item in report["told"]:
		var id := str(item.get("id", ""))
		if id == "" or shown_ids.has(id) or str(config.get_value("foia_told", id, "")) != "":
			continue
		shown_ids[id] = true
		config.set_value("foia_told", id, str(item.get("at", "")))
		changed = true
		var text := str(item.get("line", ""))
		said.append(text)
		var open := func(): world.ui.show_contractor("correspondent", "mail")
		var breakpoints = world.get("breakpoints")
		if breakpoints != null:
			breakpoints.toast(text, "Mail →", open, 8.0)
		else:
			world.ui.toast(text, "Mail →", open, 8.0)
	if changed:
		Settings.save()
