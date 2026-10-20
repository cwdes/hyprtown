extends RefCounted
## Sample versus real, as material (docs/research/hci_thesis.md move 10, rule 6 of §3.3): what is made from your
## records is made in the world's finished materials (oak, bronze, brass, granite, paper); what is only an
## illustration, a sample or demo data (the offline test server's records, the labelled sample run, an explainer in
## illustration mode) is **chalk on slate and unfired clay**, and says so in words too. One look, everywhere: the
## explainers, the traces.
##
##   const Provenance = preload("res://scripts/provenance.gd")
##   var sample := Provenance.is_sample(sidecar, run)      # offline test server, or a run whose source is "sample"
##   m.commit(self, "Tokens", false, {"token": Provenance.material("token", sample)})
##   Provenance.write(self, "SAMPLE · offline test server", at, yaw, sample)
const Kit = preload("res://scripts/nordic/interiors/interior_kit.gd")

## Finished materials, by role: the interior kit's own (scripts/nordic/interiors/interior_kit.gd TABLE).
const FINISHED := {"tray": "oak", "groove": "oak_pale", "token": "bronze", "token_failed": "granite", "card": "paper",
	"rail": "brass", "plate": "bronze", "gate_passed": "granite", "gate_failed": "soot", "cube": "ceramic",
	"tag": "paper", "dish": "ceramic", "base": "concrete", "block": "oak", "stamp": "bronze"}
## The sample look, by role: chalk (pale, dusty, flat), clay (unfired, grey-brown, matte) and slate (the board).
const SAMPLE := {"tray": "slate", "groove": "slate_worn", "token": "chalk", "token_failed": "clay_dark",
	"card": "chalk", "rail": "chalk", "plate": "clay", "gate_passed": "clay", "gate_failed": "clay_dark",
	"cube": "chalk", "tag": "chalk", "dish": "clay", "base": "slate", "block": "clay", "stamp": "clay"}
const CHALK := Color(0.74, 0.73, 0.7)
const CLAY := Color(0.56, 0.5, 0.45)
const CLAY_DARK := Color(0.3, 0.28, 0.27)
const SLATE := Color(0.13, 0.14, 0.15)
const SLATE_WORN := Color(0.2, 0.21, 0.22)
## A sample's light (the work board's words, a lamp lit by a sample record): chalk-pale and bright, not the lead's colour.
const CHALK_LIGHT := Color(0.96, 0.94, 0.86)
## Engraved ink on finished parts; chalk lettering on the sample look.
const INK := Color(0.12, 0.1, 0.08)
const CHALK_INK := Color(0.9, 0.9, 0.87, 0.92)
## The words every sample object carries.
const SAMPLE_WORDS := "SAMPLE"

static var _made := {}

## Whether what the world shows is demo data: the offline test server (`live` false: every record it holds is the
## test model's), or a run that is the labelled sample (runs.py source "sample").
static func is_sample(sidecar: Object, record: Dictionary = {}) -> bool:
	if str(record.get("source", "")) == "sample" or bool(record.get("sample", false)):
		return true
	return sidecar == null or not bool(sidecar.get("live"))

## The material for `role` in the finished or the sample look.
static func material(role: String, sample: bool) -> Material:
	var key: String = (SAMPLE if sample else FINISHED).get(role, "chalk" if sample else "oak")
	if not sample:
		return Kit.material(key)
	if not _made.has(key):
		var made := StandardMaterial3D.new()
		made.resource_name = "sample_" + key
		made.albedo_color = {"chalk": CHALK, "clay": CLAY, "clay_dark": CLAY_DARK, "slate": SLATE,
			"slate_worn": SLATE_WORN}.get(key, CHALK)
		made.roughness = 1.0
		# Matte and dry: chalk and clay take the light without a sheen, so nothing of it reads as a finished surface.
		made.metallic_specular = 0.15 if key.begins_with("chalk") else 0.3
		_made[key] = made
	return _made[key]

## The colour words are written in.
static func ink(sample: bool) -> Color:
	return CHALK_INK if sample else INK

## Words on an object: engraved (finished) or chalked (sample), lit by the room, never glowing.
static func write(parent: Node3D, text: String, at: Vector3, yaw: float, sample: bool, size := 0.0025, pitch := 0.0) -> Label3D:
	var label := Kit.engraving(parent, text, at, yaw, size, ink(sample))
	label.rotation.x = pitch
	if sample:
		label.font_size = 44  # a little rougher: chalk is never as crisp as an engraving
	return label

## The caption a sample object carries ("SAMPLE · offline test server"), or "" for one from your records.
static func caption(sample: bool, why := "offline test server") -> String:
	return "%s · %s" % [SAMPLE_WORDS, why] if sample else ""
