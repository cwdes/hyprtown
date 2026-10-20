extends RefCounted
## The interface's fonts: the project's one hard-cornered typeface, Chakra Petch (scripts/typeface.gd names it;
## DECISIONS 85 and 86), for every text style, so the interface, the nameplates and the sky display read as one;
## and IBM Plex Mono (assets/fonts/plex_mono/, SIL Open Font License) for code, diffs and commands, where a monospace is
## needed. Chakra Petch ships as static weights (300 to 600): each style takes the nearest (400 regular, 510
## medium, 590 semibold). Results are cached for reuse. Controls keep their designed heights whatever the face
## (theme.gd's button_type), and line heights come from the type table's targets (line_spacing()).
const Tokens = preload("res://scripts/ui/tokens.gd")
const Typeface = preload("res://scripts/typeface.gd")
const MONO := preload("res://assets/fonts/plex_mono/IBMPlexMono-Regular.ttf")
const FAMILY := Typeface.NAME

static var _cache := {}

## The regular face every UI font derives from.
static func base() -> FontFile:
	return Typeface.file(400)

## The typeface at a weight (400 regular, 510 medium, 590 semibold, 700 bold: the nearest shipped face) and size.
static func ui(weight: int, size: int) -> FontVariation:
	var key := "%d/%d" % [weight, size]
	if not _cache.has(key):
		var font := FontVariation.new()
		font.base_font = Typeface.file(weight)
		_cache[key] = font
	return _cache[key]

## The font for a style in Tokens.TYPE ("Body", "Headline", "Mono"...).
static func style(name: String) -> Font:
	if name == "Mono":
		return mono()
	var spec: Array = Tokens.TYPE[name]
	if name != "Eyebrow":
		return ui(spec[1], spec[0])
	# All-caps eyebrows get a pixel of tracking; the only style that does.
	if not _cache.has("Eyebrow"):
		var font := ui(spec[1], spec[0]).duplicate() as FontVariation
		font.spacing_glyph = 1
		_cache["Eyebrow"] = font
	return _cache["Eyebrow"]

## The space between lines that gives a style its target line height (Tokens.TYPE's third value): negative where the
## face is taller, which tightens wrapped lines only (a single line keeps the face's own height).
static func line_spacing(name: String) -> int:
	var spec: Array = Tokens.TYPE[name]
	return int(spec[2]) - roundi(style(name).get_height(spec[0]))

## Plex Mono, for diffs, briefs and commands.
static func mono() -> FontFile:
	return MONO

## A slanted version of a font, for italics (the typeface ships no italic).
static func slanted(font: Font) -> FontVariation:
	var key := "slant/%d" % font.get_instance_id()
	if not _cache.has(key):
		var italic := FontVariation.new()
		italic.base_font = font
		# Godot's recipe for simulated italics: Transform2D(1, slant, 0, 1, 0, 0).
		italic.variation_transform = Transform2D(Vector2(1.0, 0.2), Vector2(0.0, 1.0), Vector2.ZERO)
		_cache[key] = italic
	return _cache[key]
