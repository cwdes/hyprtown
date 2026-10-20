extends RefCounted
## The world's switchable things by name (the home office's lights and blinds today), so a picture can show the world in
## the state someone asked about, not only as it starts (DECISIONS 260). On 16 Oct the Mason's new light switch looked
## the same in its before and after pictures, both lit, and "make the computer room darker" took four jobs that each
## said done without the room ever being seen dark.
##
## A node that switches joins GROUP and answers two calls (scripts/nordic/interiors/home_wing.gd's office does):
##   switches() -> Array[Dictionary]   # each {"name": "office lights", "kind": "lights", "place": "lodge office",
##                                     #  "values": ["on", "off"], "value": "on"} (place: its room or building as
##                                     #  scripts/nordic/places.gd names it; value: what it is now)
##   set_switch(name: String, value: String) -> void   # there at once, no fade, as the game's own control leaves it
##
## A state is plain words, items split by commas: "<which> <kind> <value>" (which: words of the thing's name or place,
## or none) or a time of day. tools/shot.gd sets each camera's state before its picture and the world as it started
## for a camera without one; the Agora server writes states in this normal form (sidecar/agora_sidecar/eyes.py
## `state`), so the words here and there must stay the same.
##
##   Switches.parse("office lights off, blinds down, dusk")
##   # -> {"items": [{"which": "office", "kind": "lights", "value": "off", "said": "office lights off"}, …],
##   #     "time": "dusk", "bad": []}
##   Switches.listed(tree)        # -> ["office lights on|off=on", "office blinds up|down=up"]: values, then now
##   Switches.start(tree)         # -> {"office lights": "on", "office blinds": "up"}: the world as it started
##   Switches.apply(tree, parsed, "lodge office", started)
##   # -> {"set": ["office lights off", "office blinds down"], "missing": ["kitchen lights off"], "changed": true}
const Places = preload("res://scripts/nordic/places.gd")

const GROUP := "switchable"
## Each kind and the values it takes.
const KINDS := {"lights": ["on", "off"], "blinds": ["up", "down"]}
## Times of day: the Nordic world's lights (scripts/nordic/light.gd LIGHTS), "day" its overcast.
const TIMES := {"day": "overcast", "dusk": "dusk"}
## Words a "which" may hold that name nothing.
const FILLER := ["the", "all", "my", "of", "in", "at", "owner's", "owners"]

## A state's items, its time of day ("" for as it is) and the items it couldn't read.
static func parse(text: String) -> Dictionary:
	var items: Array[Dictionary] = []
	var time := ""
	var bad: PackedStringArray = []
	for part in text.to_lower().split(","):
		var words := part.strip_edges().split(" ", false)
		if words.is_empty():
			continue
		var said := " ".join(words)
		var count := words.size()
		if count == 1 and TIMES.has(words[0]):
			time = words[0]
		elif count >= 2 and KINDS.has(words[count - 2]) and (KINDS[words[count - 2]] as Array).has(words[count - 1]):
			items.append({"which": " ".join(words.slice(0, count - 2)), "kind": words[count - 2],
				"value": words[count - 1], "said": said})
		else:
			bad.append(said)
	return {"items": items, "time": time, "bad": bad}

## Every switchable thing in the tree, each with its node.
static func all(tree: SceneTree) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for node in tree.get_nodes_in_group(GROUP):
		if not node.has_method("switches"):
			continue
		for entry: Dictionary in node.switches():
			var copy := entry.duplicate()
			copy["node"] = node
			found.append(copy)
	return found

## Each thing, the values it takes and what it is now, as "office lights on|off=on": listed before any picture, the
## last is how the world starts, so a caller can tell a picture switched from one asked for the start ("lights on").
static func listed(tree: SceneTree) -> PackedStringArray:
	var names: PackedStringArray = []
	for entry in all(tree):
		names.append("%s %s=%s" % [entry["name"], "|".join(entry["values"]), entry["value"]])
	return names

## What each thing is now, by name: taken once before any picture, it is the world as it started.
static func start(tree: SceneTree) -> Dictionary:
	var values := {}
	for entry in all(tree):
		values[entry["name"]] = entry["value"]
	return values

## The world as it started (`started`, from start()), then each item in turn, so a thing the game switches together
## goes together (the office's switch brings its blinds down with its lights) unless a later item says otherwise. An
## item with no words of which names its kind in `place` (the camera's place: a building, or a part of one such as the
## home wing, counts for its rooms), or every thing of its kind when the camera has no place; the kitchen's "lights
## off" is never the office's. Returns what the picture shows that differs from the start or was asked ("office lights
## off"), the items that named nothing that switches so, and whether anything changed.
static func apply(tree: SceneTree, parsed: Dictionary, place: String, started: Dictionary) -> Dictionary:
	var changed := false
	for entry in all(tree):
		if started.has(entry["name"]):
			changed = _switch_to(tree, entry["name"], started[entry["name"]]) or changed
	var asked := {}
	var missing: PackedStringArray = []
	for item: Dictionary in parsed.get("items", []):
		var matched := _matching(all(tree), item, place)
		if matched.is_empty():
			missing.append(item["said"])
		for entry in matched:
			asked[entry["name"]] = true
			changed = _switch_to(tree, entry["name"], item["value"]) or changed
	var shown: PackedStringArray = []
	for entry in all(tree):
		if asked.has(entry["name"]) or entry["value"] != started.get(entry["name"], entry["value"]):
			shown.append("%s %s" % [entry["name"], entry["value"]])
	return {"set": shown, "missing": missing, "changed": changed}

## One thing to a value, read fresh (another may have moved it); whether it changed.
static func _switch_to(tree: SceneTree, name: String, value: String) -> bool:
	for entry in all(tree):
		if entry["name"] == name:
			if entry["value"] == value or not (entry["values"] as Array).has(value):
				return false
			entry["node"].set_switch(name, value)
			return true
	return false

## The things an item names: its kind, and its words of which all in the thing's name or place, else the place those
## words name ("computer room lights" -> the lodge office's); with no words, those in `place`, or all of its kind.
static func _matching(entries: Array[Dictionary], item: Dictionary, place: String) -> Array[Dictionary]:
	var kind: Array[Dictionary] = entries.filter(func(entry: Dictionary) -> bool: return entry["kind"] == item["kind"])
	var words: PackedStringArray = []
	for word in (item["which"] as String).split(" ", false):
		if not FILLER.has(word):
			words.append(word)
	if not words.is_empty():
		var named: Array[Dictionary] = kind.filter(func(entry: Dictionary) -> bool:
			var own := ("%s %s" % [entry["name"], entry["place"]]).split(" ", false)
			return Array(words).all(func(word: String) -> bool: return own.has(word)))
		if not named.is_empty():
			return named
		var found := Places.find(" ".join(words))
		return _in_place(kind, found) if found != "" else named
	return _in_place(kind, place) if place != "" else kind

## Those in a place: its own, its rooms' (named after it), and for a building or a part of one, its building's.
static func _in_place(entries: Array[Dictionary], place: String) -> Array[Dictionary]:
	var places := Places.all()
	var info: Dictionary = places.get(place, {})
	var whole: bool = info.get("kind", "") in ["building", "part"]
	return entries.filter(func(entry: Dictionary) -> bool:
		var own: String = entry["place"]
		return own == place or own.begins_with(place + " ") \
			or (whole and (places.get(own, {}) as Dictionary).get("building", "") == info.get("building", "")))
