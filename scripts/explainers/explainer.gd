extends RefCounted
## The client half of the explainer kit (docs/research/hci_thesis.md §7.1, P1; groundwork): builds an explainer object
## from the `explainer` message the Agora server makes (sidecar/agora_sidecar/explainers.py: validated, every bound
## value resolved from its record). A fixed kit, never arbitrary geometry: the model only ever chose the kind.
##
##   bars     up to 7 blocks standing on one base, heights from zero in proportion to the values (never volume), the
##            value engraved on each block's front and its label on the base; an unknown value is an empty outline
##            with "unknown", never a guess
##   tokens   one token per thing, in a row per label, so you count rather than judge sizes
##
## Every object sits on a low tray (1.2 by 0.8 m) with a plaque at its front left: who made it, its title, and "as of
## 14:32" (data) or "ILLUSTRATION · NOT YOUR DATA". Data is drawn in the world's finished materials (oak, bronze,
## concrete); an illustration in chalk on slate and clay (scripts/provenance.gd, move 10). For now only illustrations
## exist (the offline test server's demo, the tests): the grant that would let an agent make one from your records,
## `world.explain`, waits for the owner.
##
##   const Explainer = preload("res://scripts/explainers/explainer.gd")
##   var object: Node3D = Explainer.build(message)       # its origin is the tray's centre on the table top, front +Z
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")
const InteriorMesh = preload("res://scripts/nordic/interiors/interior_mesh.gd")
const Provenance = preload("res://scripts/provenance.gd")
const Records = preload("res://scripts/ui/records.gd")

const TRAY := Vector2(1.2, 0.8)
const TRAY_HEIGHT := 0.03
## Bars: the tallest block's height, the base under them, the widest block.
const BAR_MAX := 0.42
const BASE := Vector3(1.0, 0.04, 0.2)
const BAR_WIDTH := 0.12
## Tokens: their size and how many to a row.
const TOKEN_RADIUS := 0.022
const TOKEN_STEP := 0.055
const PER_ROW := 14
const MAX_BARS := 7
const MAX_TOKENS := 60

## The object for one explainer message: a Node3D named "Explainer" with "Tray", "Bar_<i>" or "Token_<i>_<k>" parts,
## their labels, and "Plaque". Its meta "values" lists [label, value] as drawn, for the tests and the 2D twin.
static func build(message: Dictionary) -> Node3D:
	var sample := str(message.get("mode", "")) != "data"
	var root := Node3D.new()
	root.name = "Explainer"
	root.set_meta("id", str(message.get("id", "")))
	root.set_meta("sample", sample)
	var m := InteriorMesh.new()
	m.box("tray", Vector3(-TRAY.x * 0.5, 0.0, -TRAY.y * 0.5), Vector3(TRAY.x * 0.5, TRAY_HEIGHT, TRAY.y * 0.5))
	m.commit(root, "Tray", true, {"tray": Provenance.material("tray", sample)})
	var items: Array = message.get("items", [])
	match str(message.get("kind", "")):
		"bars":
			bars(root, items.slice(0, MAX_BARS), str(message.get("unit", "")), sample)
		"tokens":
			tokens(root, items, sample)
	plaque(root, message, sample)
	root.set_meta("values", items.map(func(item): return [str(item.get("label", "")), item.get("value")]))
	return root

static func bars(root: Node3D, items: Array, unit: String, sample: bool) -> void:
	var top := 0.0
	for item in items:
		if item.get("value") != null:
			top = maxf(top, float(item["value"]))
	var count := maxi(items.size(), 1)
	var slot := BASE.x / count
	var width := minf(BAR_WIDTH, slot * 0.7)
	var base := InteriorMesh.new()
	var z := -0.05
	base.box("base", Vector3(-BASE.x * 0.5, TRAY_HEIGHT, z - BASE.z * 0.5), Vector3(BASE.x * 0.5, TRAY_HEIGHT + BASE.y, z + BASE.z * 0.5))
	base.commit(root, "Base", true, {"base": Provenance.material("base", sample)})
	var floor_y := TRAY_HEIGHT + BASE.y
	for index in items.size():
		var item: Dictionary = items[index]
		var x := -BASE.x * 0.5 + slot * (index + 0.5)
		var value = item.get("value")
		var block := InteriorMesh.new()
		var height := 0.0
		if value == null:
			# Unknown: an outline on the base, never a guessed height.
			for side in [-1.0, 1.0]:
				block.box("block", Vector3(x + side * width * 0.5 - 0.004, floor_y, z - width * 0.3), Vector3(x + side * width * 0.5 + 0.004, floor_y + 0.006, z + width * 0.3))
		else:
			height = BAR_MAX * float(value) / top if top > 0.0 else 0.0
			if height > 0.0005:
				block.box("block", Vector3(x - width * 0.5, floor_y, z - width * 0.5), Vector3(x + width * 0.5, floor_y + height, z + width * 0.5))
		var made := block.commit(root, "Bar_%d" % index, true, {"block": Provenance.material("block", sample)})
		if made:
			made.set_meta("height", height)
		var figure := "unknown" if value == null else number_words(float(value), unit)
		Provenance.write(root, figure, Vector3(x, floor_y + maxf(height, 0.0) * 0.5 + 0.02, z + width * 0.5 + 0.002), 0.0, sample, 0.0009 if width > 0.08 else 0.0007).name = "Value_%d" % index
		Provenance.write(root, str(item.get("label", "")), Vector3(x, TRAY_HEIGHT + BASE.y * 0.5, z + BASE.z * 0.5 + 0.002), 0.0, sample, 0.0007).name = "Label_%d" % index

static func tokens(root: Node3D, items: Array, sample: bool) -> void:
	var m := InteriorMesh.new()
	var failed := InteriorMesh.new()
	var rows := 0
	var drawn := 0
	for index in items.size():
		var item: Dictionary = items[index]
		var value = item.get("value")
		var z := -TRAY.y * 0.5 + 0.12 + rows * 0.11
		Provenance.write(root, str(item.get("label", "")) + ("  unknown" if value == null else ""), Vector3(-TRAY.x * 0.5 + 0.17, TRAY_HEIGHT + 0.002, z), 0.0, sample, 0.0008, -PI / 2).name = "Label_%d" % index
		var count := 0 if value == null else mini(int(value), MAX_TOKENS - drawn)
		var into := failed if str(item.get("label", "")).to_lower().contains("fail") else m
		for k in count:
			var at := Vector3(-TRAY.x * 0.5 + 0.36 + (k % PER_ROW) * TOKEN_STEP, TRAY_HEIGHT, z + (k / PER_ROW) * 0.06)
			into.cylinder("token", at, TOKEN_RADIUS, 0.008, 18)
			var marker := Node3D.new()
			marker.name = "Token_%d_%d" % [index, k]
			marker.position = at
			root.add_child(marker)
		drawn += count
		rows += 1 + maxi(count - 1, 0) / PER_ROW
	m.commit(root, "Tokens", true, {"token": Provenance.material("token", sample)})
	failed.commit(root, "TokensFailed", true, {"token": Provenance.material("token_failed", sample)})

## The plaque at the front left: who made it, the title, and as of when, or that it is an illustration.
static func plaque(root: Node3D, message: Dictionary, sample: bool) -> void:
	var made := str(message.get("made_at", ""))
	var when := "ILLUSTRATION · NOT YOUR DATA" if sample else ("live" if str(message.get("freshness", "")) == "live" else "as of " + Records.format_time(made))
	var words := "%s\nby %s · %s" % [str(message.get("title", "")), str(message.get("by", "")).capitalize(), when]
	var label := Provenance.write(root, words, Vector3(-TRAY.x * 0.5 + 0.3, TRAY_HEIGHT + 0.002, TRAY.y * 0.5 - 0.07), 0.0, sample, 0.0007, -PI / 2)
	label.name = "Plaque"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

## A value as engraved: "$0.42" for dollars, else the number (whole when it is whole) and its unit.
static func number_words(value: float, unit: String) -> String:
	if unit == "usd":
		return "$%.2f" % value
	var said := str(int(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value
	return said if unit == "" else "%s %s" % [said, unit]
