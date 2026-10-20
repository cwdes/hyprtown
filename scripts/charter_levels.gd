extends RefCounted
## Trust levels as the world shows them (charter v2, DECISIONS 140): Watch, Suggest, Do with my OK, Do and tell me, per
## agent and per permission, with sending, spending, publishing and deleting locked at asking first.
##
## Presentation only. The Agora server decides (sidecar/agora_sidecar/charter.py, resolve_level()); this mirrors its
## table to say in plain words what each level means, and reads a v1 server's grants ("allow", "ask") as the levels
## they became (tell, ask). It grants, checks and changes nothing.
##
##   const Levels = preload("res://scripts/charter_levels.gd")
##   Levels.is_v2(sidecar.charter)                       # the server sends levels and takes changes
##   Levels.level(sidecar.charter, record, "world.change")   # "ask"
##   Levels.meaning("tell", capability)                  # "It acts on its own, then tells you what it did."

const LEVELS := ["watch", "suggest", "ask", "tell"]
const OFF := "deny"
## The page's control, lowest first: Off, then the four levels.
const STEPS := ["deny", "watch", "suggest", "ask", "tell"]
const NAMES := {"deny": "Off", "watch": "Watch", "suggest": "Suggest", "ask": "Do with my OK", "tell": "Do and tell me"}
## "What does this mean?": one line per level, in general.
const MEANS := {
	"deny": "Off: it can't use this at all.",
	"watch": "It only looks: it can read what this covers, and nothing more.",
	"suggest": "It drafts and proposes; nothing it suggests is carried out.",
	"ask": "It asks you first, every time.",
	"tell": "It acts on its own, then tells you what it did.",
}
const RISKS := ["read", "draft", "change", "outward", "money", "destructive"]
const ALWAYS_ASK_RISKS := ["outward", "money", "destructive"]
## Asking before each use is built only for these; reads and drafts either can or can't (charter.ASK_BUILT_RISKS).
const ASK_BUILT_RISKS := ["change", "outward", "money", "destructive"]
const RISK_WORDS := {
	"read": "Only looks",
	"draft": "Writes things for you to see; changes nothing else",
	"change": "Changes things in your Hyprtown",
	"outward": "Reaches other people or public places",
	"money": "Spends money",
	"destructive": "Deletes, or can't be undone",
}
## A v1 grant's mode as the level it became (charter.V1_LEVELS); "suggest" is a v2 mode the server may send.
const MODE_LEVELS := {"allow": "tell", "ask": "ask", "suggest": "suggest"}

## Whether the server's charter has levels (schema v2): only then does the page change anything.
static func is_v2(charter: Dictionary) -> bool:
	return int(charter.get("schema_version", 1)) >= 2

## A capability's risk; a v1 server's capabilities have none, and are taken as changes.
static func risk(capability: Dictionary) -> String:
	var value := str(capability.get("risk", ""))
	return value if RISKS.has(value) else "change"

## Whether no level lets it act on its own (sending, spending, publishing, deleting).
static func always_asks(capability: Dictionary) -> bool:
	return bool(capability.get("always_ask", false)) or ALWAYS_ASK_RISKS.has(risk(capability))

## The level a contractor holds a capability at: its v2 level, or its v1 mode as a level; "deny" if it holds none.
static func level(charter: Dictionary, record: Dictionary, capability_id: String) -> String:
	if is_v2(charter) and record.has("levels"):
		return str(record["levels"].get(capability_id, OFF))
	return str(MODE_LEVELS.get(str(record.get("grants", {}).get(capability_id, "")), OFF))

## The capabilities the charter lets it hold at all (only those can be set on the page), in the charter's order.
static func held(charter: Dictionary, record: Dictionary) -> Array:
	var ids: Array = record.get("held", []) if is_v2(charter) and record.has("held") else record.get("grants", {}).keys()
	var out := []
	for capability in charter.get("capabilities", []):
		if ids.has(capability["id"]):
			out.append(capability["id"])
	return out

## What the server's table does with this level: "act", "report" (act, then a report), "ask", "suggest" or "refuse".
static func outcome(level_id: String, capability: Dictionary) -> String:
	var kind := risk(capability)
	if not LEVELS.has(level_id):
		return "refuse"
	if always_asks(capability):
		return {"watch": "refuse", "suggest": "suggest"}.get(level_id, "ask")
	if level_id == "watch":
		return "act" if kind == "read" else "refuse"
	if level_id == "ask":
		return "ask"
	if kind == "read" or kind == "draft":
		return "act"
	if level_id == "suggest":
		return "suggest"
	return "report"

## The mode the server enforces for a level (what `grants` carries): "allow", "ask", "suggest", or "" for none. For
## tools and tests that build the server's charter message from data/charter.json.
static func mode(level_id: String, capability: Dictionary) -> String:
	return {"act": "allow", "report": "allow", "ask": "ask", "suggest": "suggest"}.get(outcome(level_id, capability), "")

## {capability id: mode} for a contractor's levels, as the server's `grants` would say them.
static func modes(levels: Dictionary, capabilities: Array) -> Dictionary:
	var out := {}
	for capability in capabilities:
		var id: String = capability["id"]
		if levels.has(id):
			var value := mode(str(levels[id]), capability)
			if value != "":
				out[id] = value
	return out

## Whether the page may set this level (charter._settable): never past asking where it always asks; never "Do with my
## OK" where asking first isn't built (reads and drafts).
static func settable(level_id: String, capability: Dictionary) -> bool:
	if level_id == OFF:
		return true
	if not LEVELS.has(level_id) or (always_asks(capability) and level_id == "tell"):
		return false
	return not (level_id == "ask" and not ASK_BUILT_RISKS.has(risk(capability)))

## What this level means for this permission, in one plain line.
static func meaning(level_id: String, capability: Dictionary) -> String:
	if level_id == OFF:
		return MEANS[OFF]
	if level_id == "tell" and always_asks(capability):
		return "Locked: this always asks you first, whatever the level."
	if level_id == "ask" and not ASK_BUILT_RISKS.has(risk(capability)):
		return "Asking before each use isn't built for this, so at this level it does nothing."
	match outcome(level_id, capability):
		"refuse":
			return "Watching gives it nothing here: this is more than looking."
		"act":
			return "It reads this on its own." if risk(capability) == "read" else "It does this on its own; it changes nothing else."
		"report":
			return MEANS["tell"]
		"ask":
			return MEANS["ask"]
		"suggest":
			return "It can only propose this; nothing is carried out unless you raise the level."
	return ""

## A grant's mode in words, for chips and lists ("on its own", "asks you first", "suggests only").
static func mode_text(mode_id: String) -> String:
	return {"allow": "on its own", "suggest": "suggests only"}.get(mode_id, "asks you first")
