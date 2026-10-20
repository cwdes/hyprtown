extends RefCounted
## The world browser's engine, from GDScript (DECISIONS 100): Chromium (CEF) in a process tree of its own,
## `agora-browser-host`, drawing pages into textures through the `agora_browser` GDExtension (browser/, Rust).
##
## The extension is not in git: tools/build_browser.sh builds it into addons/agora_browser/bin/. Its .gdextension file
## sits in a folder the editor ignores, so a checkout without the build loads nothing and says nothing; this loads it
## at run time, once, only when the library is there. Its classes (BrowserEngine, BrowserView) are reached through
## ClassDB, never by name in a script, so every script here parses without them.
##
## Profiles (DECISIONS 100, 123): the owner's screens and the Browser panel use `owner`, a persistent Chromium profile
## (cookies, logins) in AGORA_HOME/browser/owner (~/.agent-agora/browser/owner), outside git, folder mode 0700. The
## agent screens (Builder's hall) use `agents` beside it (~/.agent-agora/browser/agents), which shares nothing with the
## owner's: it loads only the agent pages the Agora server serves from its records (agent_pages(): the server on this
## computer, at its port, under /screen/), runs no script, keeps no session, downloads nothing and opens no window;
## and the owner's profile never loads anything from that port. The host holds both rules (browser/protocol's
## policy.rs), whatever a page or a script in the game asks. No debugging port is ever opened: the host is driven only
## through the socket pair the extension made.
const EXTENSION := "res://addons/agora_browser/agora_browser.gdextension"
const LIBRARY := "res://addons/agora_browser/bin/linux/libagora_browser.so"
const HOST := "res://addons/agora_browser/bin/linux/agora-browser-host"
const OWNER_PROFILE := "owner"
const AGENTS_PROFILE := "agents"

## Tests set this to see what a checkout without the build shows, whatever this machine has.
static var pretend_unbuilt := false
static var _tried := false
static var _loaded := false
static var _stale := -1

## Whether tools/build_browser.sh has been run here (and this is a platform it builds for).
static func built() -> bool:
	if pretend_unbuilt:
		return false
	return OS.get_name() == "Linux" and FileAccess.file_exists(LIBRARY) and FileAccess.file_exists(HOST)

## Loads the extension if it was built; true once its classes exist.
static func ensure_loaded() -> bool:
	if pretend_unbuilt:
		return false
	if _tried:
		return _loaded
	_tried = true
	if not built():
		return false
	var status := GDExtensionManager.LOAD_STATUS_ALREADY_LOADED if GDExtensionManager.is_extension_loaded(EXTENSION) \
		else GDExtensionManager.load_extension(EXTENSION)
	_loaded = (status == GDExtensionManager.LOAD_STATUS_OK or status == GDExtensionManager.LOAD_STATUS_ALREADY_LOADED) \
		and ClassDB.class_exists("BrowserEngine")
	return _loaded

## Where the profiles live: AGORA_HOME/browser (the Agora server's home; ~/.agent-agora by default).
static func profile_root() -> String:
	var home := OS.get_environment("AGORA_HOME")
	if home == "":
		home = OS.get_environment("HOME").path_join(".agent-agora")
	return home.path_join("browser")

## Where the agent screens' pages are: the Agora server on this computer (its port, AGORA_PORT, as the world's
## connection uses), under /screen/. The host lets an agent profile load only these, and the owner's never.
static func agent_pages() -> String:
	var port := OS.get_environment("AGORA_PORT")
	return "http://127.0.0.1:%d/screen/" % (port.to_int() if port.is_valid_int() and port.to_int() > 0 else 8765)

## Where accepted downloads are saved: the desktop's Downloads folder.
static func downloads_dir() -> String:
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	return folder if folder != "" else OS.get_environment("HOME").path_join("Downloads")

## "unbuilt", "off", "starting", "ready", "stopped" or "failed: <why>".
static func status() -> String:
	if not ensure_loaded():
		return "unbuilt"
	if stale():
		return "failed: it was built from older code. tools/build_browser.sh builds it again."
	return str(ClassDB.class_call_static("BrowserEngine", "status"))

## Whether the built extension is older than these scripts (its start() takes the agent pages since DECISIONS 123): a
## checkout updated without rebuilding says so rather than calling it wrongly.
static func stale() -> bool:
	if _stale < 0:
		_stale = 1
		for method in ClassDB.class_get_method_list("BrowserEngine", true):
			if method["name"] == "start":
				_stale = 0 if (method["args"] as Array).size() == 3 else 1
	return _stale == 1

## Starts the host (once for the whole game).
static func start() -> bool:
	if not ensure_loaded() or stale():
		return false
	return bool(ClassDB.class_call_static("BrowserEngine", "start", profile_root(), downloads_dir(), agent_pages()))

## A new page (a BrowserView), or null when the host isn't running.
static func open(profile: String, url: String, size: Vector2i, scale: float, fps: int) -> Object:
	if not ensure_loaded():
		return null
	return ClassDB.class_call_static("BrowserEngine", "open", profile, url, size, scale, fps)

## {"url": ...} or {"error": ...}: what typing `text` into an address bar opens.
static func resolve(text: String) -> Dictionary:
	if not ensure_loaded():
		return {"error": "The browser isn't built."}
	return ClassDB.class_call_static("BrowserEngine", "resolve_address", text)

## The host's process id while it runs, else 0.
static func host_pid() -> int:
	return int(ClassDB.class_call_static("BrowserEngine", "host_pid")) if _loaded else 0

static func chromium_version() -> String:
	return str(ClassDB.class_call_static("BrowserEngine", "chromium_version")) if ensure_loaded() else ""

## Pumps the host's messages now (it happens once a frame anyway; more often does nothing more).
static func poll() -> void:
	if _loaded:
		ClassDB.class_call_static("BrowserEngine", "poll")

static func stop() -> void:
	if _loaded:
		ClassDB.class_call_static("BrowserEngine", "stop")

## The words a screen shows for an engine status, honestly (never a picture of a page that isn't there).
static func status_words(engine_status: String) -> String:
	match engine_status:
		"unbuilt":
			return "The browser isn't built on this computer.\ntools/build_browser.sh builds it."
		"off":
			return "Off"
		"starting":
			return "Starting the browser…"
		"stopped":
			return "The browser stopped.\nE starts it again."
	if engine_status.begins_with("failed"):
		return "The browser couldn't start:\n%s" % engine_status.trim_prefix("failed: ")
	return ""
