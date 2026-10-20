extends RefCounted
## The hard-cornered typeface: Chakra Petch (Cadson Demak, SIL Open Font License 1.1; DECISIONS 85), shipped in
## assets/fonts/chakra_petch/ with its licence (OFL.txt), so it renders the same on every machine, offline and in
## the headless tests. The sky display (scripts/nordic/sky_display.gd) and every text style of the interface
## (scripts/ui/fonts.gd, which the nameplates read too) take it from here; DECISIONS 86.
##   const Typeface = preload("res://scripts/typeface.gd")
##   label.add_theme_font_override("font", Typeface.file(500))   # 300 light, 400 regular, 500 medium, 600 semibold
const FOLDER := "res://assets/fonts/chakra_petch/"
const FILES := {300: "ChakraPetch-Light.ttf", 400: "ChakraPetch-Regular.ttf", 500: "ChakraPetch-Medium.ttf",
	600: "ChakraPetch-SemiBold.ttf"}
const NAME := "Chakra Petch"

## The face nearest `weight` (CSS weights: 300 to 600 are shipped).
static func file(weight: int = 400) -> FontFile:
	var nearest := 400
	for each: int in FILES:
		if absi(each - weight) < absi(nearest - weight):
			nearest = each
	return load(FOLDER + FILES[nearest]) as FontFile
