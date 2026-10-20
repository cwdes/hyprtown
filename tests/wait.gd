extends RefCounted
## The tests' harness.
##
## Waiting: for the thing a test is about to check, a frame at a time, rather than for a fixed time that a loaded
## machine (or a window drawing every frame) can overrun (a toast still sliding in fails its position check).
## until() returns whether it came true in time; the test's own assert then says what was expected.
##   const Wait = preload("res://tests/wait.gd")
##   await Wait.until(self, func(): return prompt.visible)
##
## The verdict: a failed assert() in a run without the editor's debugger (every test run, headless or windowed)
## prints SCRIPT ERROR, abandons the rest of its function and nothing more: the caller carries on, to the test's
## PASS line and exit code 0. So loading this script starts counting every error the run logs (a failed assert, a
## push_error, an engine ERROR; not warnings), and a test ends with done() instead of print("PASS...") and quit():
## the PASS line and exit 0 only when nothing failed, else a FAIL line with the count and the first error, and exit 1.
##   Wait.done(self, "PASS: what it showed")

static var errors := Errors.new()

static func _static_init() -> void:
	OS.add_logger(errors)

## The time it allows is the game's as well as the clock's: it gives up only once `seconds` have passed on the
## clock and the physics has stepped through them too. A window can stall for seconds (a shader compiling the first
## time a room is drawn) while the physics steps at most a few frames to catch up, and a walk or a motion lags as far.
static func until(tree: SceneTree, ready: Callable, seconds: float = 3.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	var frames := Engine.get_physics_frames() + int(ceilf(seconds * Engine.physics_ticks_per_second))
	while not ready.call():
		if Time.get_ticks_msec() > deadline and Engine.get_physics_frames() > frames:
			return false
		await tree.process_frame
	return true

## Ends the test: prints its PASS line and quits with 0 when the run logged no error, else prints FAIL and quits with 1.
static func done(tree: SceneTree, passed: String) -> void:
	var count := errors.total()
	if count == 0:
		print(passed)
		tree.quit(0)
	else:
		print("FAIL: %d error%s logged (a failed check among them fails the test); the first: %s" % [count, "" if count == 1 else "s", errors.first_error()])
		tree.quit(1)

## Every error the engine logs, from any thread (the logger is called on the thread that logged).
class Errors extends Logger:
	var mutex := Mutex.new()
	var count := 0
	var first := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		if first == "":
			first = "%s (%s:%d, %s)" % [rationale if rationale != "" else code, file, line, function]
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func total() -> int:
		mutex.lock()
		var value := count
		mutex.unlock()
		return value

	func first_error() -> String:
		mutex.lock()
		var value := first
		mutex.unlock()
		return value
