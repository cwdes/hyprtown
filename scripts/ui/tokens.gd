extends RefCounted
## The design system's numbers, in logical px (1 canvas px = 1 pt): spacing, radii, colour, type and motion.
## Every 2D surface takes its measures from here so the interface reads as one material; pages ask the
## theme (scripts/ui/theme.gd) and kit for these rather than repeating them.

# ---- spacing (4-pt grid) ------------------------------------------------------------
const SPACING := [2, 4, 6, 8, 12, 16, 20, 24, 32, 40]
const PANEL_PAD_H := 20
const PANEL_PAD_V := 16
const CARD_PAD := 16
## Between cards, inside cards, between chips.
const CARD_GAP := 12
const CARD_INNER := 8
const CHIP_GAP := 6
## Floating chrome sits this far from the window's top and sides.
const CHROME_TOP := 20
const CHROME_SIDE := 24
## Chat: between turns, and between messages from the same role.
const TURN_GAP := 18
const SAME_ROLE_GAP := 8

# ---- radii ----------------------------------------------------------------------------
const RADIUS_PANEL := 28
const RADIUS_COMPOSER := 20
const RADIUS_BUBBLE := 18
const RADIUS_CARD := 16
const RADIUS_READING := 12
const RADIUS_KEYCAP := 6
## Any radius at least half the height draws a capsule (StyleBoxFlat clamps it).
const CAPSULE := 999
const CORNER_DETAIL := 12

# ---- colour ---------------------------------------------------------------------------
## A calm, cool-neutral palette (DECISIONS 86) that need not match the world's colours one-to-one: cool white
## ink on slate glass, and one restrained accent, a pale glacier blue. The agents' own colours do match it (DECISIONS 264).
const INK := Color("eef2f5")
## Text levels over glass: primary, secondary (supporting text), tertiary (hints, placeholders, disabled only).
const PRIMARY := INK
const SECONDARY := Color(INK, 0.72)
const SECONDARY_HC := Color(INK, 0.85)
const TERTIARY := Color(INK, 0.48)
## White fills over glass, by use.
const FILL_ROW := Color(1, 1, 1, 0.06)
const FILL_COMPOSER := Color(1, 1, 1, 0.07)
const FILL_BUTTON := Color(1, 1, 1, 0.08)
const FILL_KEYCAP := Color(1, 1, 1, 0.10)
const FILL_BUBBLE := Color(1, 1, 1, 0.11)
const FILL_HOVER := Color(1, 1, 1, 0.14)
const FILL_SELECTED := Color(1, 1, 1, 0.18)
const FILL_PRESSED := Color(1, 1, 1, 0.20)
const FILL_DISABLED := Color(1, 1, 1, 0.04)
const FILL_CARD := Color(1, 1, 1, 0.05)
## 1 px separators and hairlines, used sparingly.
const SEPARATOR := Color(1, 1, 1, 0.12)
const HAIRLINE := Color(1, 1, 1, 0.14)
## Glacier blue, the one accent: only for primary actions, the focus ring and the selected place; ink is text on it.
const ACCENT := Color("9cc9e4")
const ACCENT_INK := Color("0b1820")
## Your own colour, where you are shown as one of the cast: your body's knitted yoke and seam in the world and your
## avatar here (DECISIONS 264); the glacier blue deepened to a modest dyed wool. The agents' colours are their records'
## accents, the colours they wear in the world (Records.contractor_color).
const YOU := Color("688499")
## Status (Apple's dark system colours) and their Increase Contrast versions.
const SUCCESS := Color("30d158")
const NEEDS_YOU := Color("ff9230")
const FAILED := Color("ff4245")
const INFO := Color("0091ff")
const SUCCESS_HC := Color("4ad968")
const NEEDS_YOU_HC := Color("ffa056")
const FAILED_HC := Color("ff6165")
const INFO_HC := Color("5cb8ff")
## Offline, unknown and not-built-yet things.
const OFFLINE := Color("98989d")
## Opaque surfaces: dense reading (diffs, briefs, logs) and Solid glass, cool slate.
const READING := Color("0c1013")
const SOLID := Color("171b1f")
const GLASS_TINT := Color("0c1014")
## Tooltips and menus.
const POPUP := Color("171b1f")

# ---- type: [size, weight, line height] ----------------------------------------------------
## Chakra Petch (scripts/ui/fonts.gd), in points. The line height is the target; Fonts.line_spacing() adds what
## the face leaves. "Label" (13/590) is for controls; its theme variation is named "Strong" because "Label" is
## Godot's own type name.
const TYPE := {
	"Title": [22, 590, 28],
	"Headline": [17, 590, 22],
	"Subhead": [15, 590, 20],
	"Chat": [15, 400, 23],
	"Body": [14, 400, 20],
	"Label": [13, 590, 18],
	"Callout": [13, 400, 18],
	"Caption": [12, 400, 16],
	"CaptionStrong": [12, 510, 16],
	"Eyebrow": [11, 590, 14],
	"Mono": [13, 400, 20],
}
const MIN_TEXT_SIZE := 11

# ---- motion (seconds) -------------------------------------------------------------------
const MOTION_TAP := 0.06
const MOTION_HOVER := 0.12
const MOTION_FADE := 0.20
const MOTION_MATERIALIZE := 0.30
const MOTION_ENTER := 0.45
## Reduce Motion replaces movement with a plain fade of this length.
const MOTION_REDUCED_FADE := 0.15

## Increase Contrast, read once at startup (see increase_contrast()) so every surface agrees.
static var high_contrast := false

## macOS accessibility settings. Each DisplayServer call returns -1 when unknown (headless), treated as off.
static func reduce_transparency() -> bool:
	return DisplayServer.accessibility_should_reduce_transparency() == 1

static func increase_contrast() -> bool:
	return DisplayServer.accessibility_should_increase_contrast() == 1

static func reduce_motion() -> bool:
	return DisplayServer.accessibility_should_reduce_animation() == 1

## The theme variation that draws a type-table style on a Label.
static func variation(style: String) -> String:
	return "Strong" if style == "Label" else style

## A token colour as it should be drawn now: Increase Contrast swaps secondary text and status colours
## for their stronger versions. Other colours pass through.
static func resolve(color: Color) -> Color:
	if not high_contrast:
		return color
	if color == SECONDARY:
		return SECONDARY_HC
	return {SUCCESS: SUCCESS_HC, NEEDS_YOU: NEEDS_YOU_HC, FAILED: FAILED_HC, INFO: INFO_HC}.get(color, color)

## A status colour for chips and dots: fill, dot and text all derive from it.
static func chip_text(color: Color) -> Color:
	return resolve(color).lerp(Color.WHITE, 0.45)
