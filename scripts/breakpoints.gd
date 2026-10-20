extends Node
## Breakpoint delivery (docs/research/hci_thesis.md move 7, after Iqbal & Bailey 2008): news that can wait waits for a
## natural pause, so it never lands in the middle of something. You are in the middle of something while
##   a page is open (reading, chatting, deciding)        "page"
##   you use a screen (the TV, the office's browser)   "screen"
##   you are talking (holding the talk key, the words  "talking"
##     waiting to be sent)
##   Genesis is saying its first hello                  "meeting"
## and the pause comes when that ends: you close the page, leave the screen, finish speaking (a travel closes the page
## too, so arriving anywhere, Home included, is one). Sitting with no screen in use is not a reason to wait on its own
## (DECISIONS 257: a sofa isn't the middle of something), but sitting facing one that shows a page holds walk-overs
## (walk_held(): nobody walks into the view); at a screen, what needs you reaches you there instead
## (scripts/browser/screen_notices.gd). What can wait: Genesis'
## lines about work under way (scripts/notices.gd asks busy()), a newcomer moving in. What never waits: a request for
## your approval, a question for you, and anything answering what you just did (those toasts go straight to
## ui.toast()). Held news is let out one by one, a moment apart, so the two toasts never crowd; the same news twice is
## held once. Nothing is dropped, and nothing is said that the records didn't say.
signal reached(reason: String)

## Seconds between two held toasts let out at a pause.
const STAGGER := 1.5

var world: Node3D
## Toasts waiting for a pause: {text, action_text, action, seconds, shown}.
var held: Array[Dictionary] = []
## Why you are busy now ("" when you aren't), as last measured, and the last pause reached.
var busy_now := ""
var last_reached := ""
var _next := 0.0

func setup(owner_world: Node3D) -> void:
	world = owner_world

## Why you are in the middle of something now, or "".
func busy_reason() -> String:
	var ui = world.get("ui")
	if ui != null and ui.modal != null and ui.modal.visible:
		return "page"
	if at_screen():
		return "screen"
	var voice = world.get("voice")
	if voice != null and str(voice.phase) in ["listening", "hearing", "confirming"]:
		return "talking"
	var notices = world.get("notices")
	if notices != null and notices.is_showing() and str(notices.showing_key) == "first-run":
		return "meeting"
	return ""

func busy() -> bool:
	return busy_reason() != ""

## Whether you are using a screen now (room view or full screen): nobody walks over meanwhile (scripts/finds.gd).
func at_screen() -> bool:
	var screen_use = world.get("screen_use") if world != null else null
	return screen_use != null and screen_use.in_use()

## Whether you sit facing a screen that shows a page (the sofa and the TV playing, without using it): not busy (toasts
## come as usual), but nobody walks into that view either (DECISIONS 257).
func watching() -> bool:
	var seating = world.get("seating") if world != null else null
	if seating == null or str(seating.get("phase")) != "seated" or seating.get("seat") == null:
		return false
	var screen = seating.seat.get("screen")
	return screen != null and is_instance_valid(screen) and screen.has_method("showing_picture") and screen.showing_picture()

## Whether walking over to you waits: at a screen, or watching one.
func walk_held() -> bool:
	return at_screen() or watching()

## A toast that can wait for a pause: shown now if you aren't busy (and nothing is queued before it), else held.
## `shown` is called when it really shows (a thread's summary is then marked delivered, scripts/meetings.gd); `key`
## names the record it is about (scripts/ui/toasts.gd), so whether it is still on screen can be asked.
func toast(text: String, action_text: String = "", action: Callable = Callable(), seconds: float = 4.0,
		shown: Callable = Callable(), key: String = "") -> void:
	if text == "" or held.any(func(entry): return entry["text"] == text):
		return
	if not busy() and held.is_empty():
		world.ui.toast(text, action_text, action, seconds, key)
		if shown.is_valid():
			shown.call()
		return
	held.append({"text": text, "action_text": action_text, "action": action, "seconds": seconds, "shown": shown,
		"key": key})

func _process(delta: float) -> void:
	var reason := busy_reason()
	if reason == "" and busy_now != "":
		# The pause: what you were in the middle of has ended.
		last_reached = {"page": "closed a page", "screen": "left the screen", "talking": "finished talking",
			"meeting": "met Genesis"}.get(busy_now, busy_now)
		_next = 0.0
		reached.emit(last_reached)
	busy_now = reason
	if reason != "" or held.is_empty():
		return
	_next -= delta
	if _next > 0.0:
		return
	var entry: Dictionary = held.pop_front()
	world.ui.toast(entry["text"], entry["action_text"], entry["action"], entry["seconds"], str(entry.get("key", "")))
	var shown: Callable = entry.get("shown", Callable())
	if shown.is_valid():
		shown.call()
	_next = STAGGER
