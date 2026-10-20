extends RefCounted
## The interface theme, built from the tokens: named text styles, capsule controls, fills that sit on the
## glass, opaque reading surfaces and quiet scroll bars. Pages pick a look with `theme_type_variation`
## (a style name from Tokens.TYPE, or a variation listed below) instead of overriding sizes and colours.
##
## Label: one variation per style in Tokens.TYPE ("Title", "Headline", "Subhead", "Chat", "Body",
##   "Strong" for the Label style, "Callout", "Caption", "CaptionStrong", "Eyebrow", "Mono") and "KeycapText".
## RichTextLabel: "ChatText" (15/23), "BodyText" (14/20).
## Button: the default is the capsule; "Primary", "Ghost", "Destructive", "Small", "SmallPrimary" (a toast's
##   action), "Segment", "Attention" (a Ghost tinted for something waiting on you), "Floating" (an opaque pill
##   over scrolling content), "Row" (a whole-row button in a list), the chat's 24 px "InlineLink" and "InlineQuiet",
##   and 32 px circles "IconButton",
##   "IconPrimary", "IconGhost"; the ornament's narrower "OrnamentSegment", "OrnamentGhost", "OrnamentAttention".
## PanelContainer: "Card", "Surface", "Bubble", "ComposerBox" (and "ComposerBoxFocus" while its field has
##   focus), "Track" (and the ornament's "OrnamentTrack", its selection in the accent), "Keycap", "CodeChip", "CodeBlock", and the clear "GlassPanel" / "GlassCapsule" / "GlassOrnament" /
##   "GlassButtonHolder" that hold content over a glass surface.
## TextEdit: "ComposerInput" (borderless, Chat type, for a field inside a ComposerBox).
const Tokens = preload("res://scripts/ui/tokens.gd")
const Fonts = preload("res://scripts/ui/fonts.gd")

## `high_contrast` follows macOS Increase Contrast: stronger secondary text and status colours, and
## outlined controls.
static func make_theme(high_contrast: bool = false) -> Theme:
	var theme := Theme.new()
	theme.default_font = Fonts.style("Body")
	theme.default_font_size = 14
	var secondary := Tokens.SECONDARY_HC if high_contrast else Tokens.SECONDARY
	add_labels(theme)
	add_rich_labels(theme)
	add_buttons(theme, secondary, high_contrast)
	add_panels(theme)
	add_text_fields(theme, secondary)
	add_readers(theme)
	add_scrolling(theme)
	add_popups(theme)
	return theme

## A rounded fill with padding, and optionally a border.
static func box(fill: Color, radius: int, pad_h: float = 0.0, pad_v: float = 0.0, border: Color = Color.TRANSPARENT, border_width: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.corner_detail = Tokens.CORNER_DETAIL
	style.content_margin_left = pad_h
	style.content_margin_right = pad_h
	style.content_margin_top = pad_v
	style.content_margin_bottom = pad_v
	if border_width > 0:
		style.border_color = border
		style.set_border_width_all(border_width)
	return style

## Nothing drawn, only padding: for containers over glass and for fields inside a drawn box.
static func clear(pad_h: float = 0.0, pad_v: float = 0.0) -> StyleBoxEmpty:
	var style := StyleBoxEmpty.new()
	style.content_margin_left = pad_h
	style.content_margin_right = pad_h
	style.content_margin_top = pad_v
	style.content_margin_bottom = pad_v
	return style

## The keyboard focus ring: 2 px of accent just inside the control's edge (4.7 hides it for mouse focus). Inside, not
## outside: a scroll clips what lies past its edge, and rows and buttons often sit right on it, where a ring outside
## lost its sides. On an accent fill (a primary action) the ring is the accent's dark ink instead.
static func ring(radius: int, color: Color = Color(Tokens.ACCENT, 0.9)) -> StyleBoxFlat:
	var style := box(Color.TRANSPARENT, radius, 0.0, 0.0, color, 2)
	style.draw_center = false
	return style

static func add_labels(theme: Theme) -> void:
	for style in Tokens.TYPE:
		var spec: Array = Tokens.TYPE[style]
		var type := Tokens.variation(style)
		theme.set_type_variation(type, "Label")
		set_text(theme, type, Fonts.style(style), spec[0], Fonts.line_spacing(style))
	# Plain Labels read as Body.
	set_text(theme, "Label", Fonts.style("Body"), 14, Fonts.line_spacing("Body"))
	theme.set_type_variation("KeycapText", "Label")
	set_text(theme, "KeycapText", Fonts.ui(590, 12), 12, 0)
	theme.set_type_variation("TooltipLabel", "Label")
	set_text(theme, "TooltipLabel", Fonts.style("Caption"), 12, Fonts.line_spacing("Caption"))

static func set_text(theme: Theme, type: String, font: Font, size: int, line_spacing: int) -> void:
	theme.set_font("font", type, font)
	theme.set_font_size("font_size", type, size)
	theme.set_constant("line_spacing", type, line_spacing)
	theme.set_color("font_color", type, Tokens.INK)

static func add_rich_labels(theme: Theme) -> void:
	for spec in [["RichTextLabel", "Body"], ["BodyText", "Body"], ["ChatText", "Chat"]]:
		var type: String = spec[0]
		var size: int = Tokens.TYPE[spec[1]][0]
		if type != "RichTextLabel":
			theme.set_type_variation(type, "RichTextLabel")
		var regular := Fonts.style(spec[1])
		var bold := Fonts.ui(590, size)
		theme.set_font("normal_font", type, regular)
		theme.set_font("bold_font", type, bold)
		theme.set_font("italics_font", type, Fonts.slanted(regular))
		theme.set_font("bold_italics_font", type, Fonts.slanted(bold))
		theme.set_font("mono_font", type, Fonts.mono())
		for item in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"]:
			theme.set_font_size(item, type, size)
		theme.set_font_size("mono_font_size", type, Tokens.TYPE["Mono"][0])
		# RichTextLabel adds line_separation after the last line too; the text sits a little looser than Labels.
		theme.set_constant("line_separation", type, Fonts.line_spacing(spec[1]))
		theme.set_color("default_color", type, Tokens.INK)
		theme.set_color("selection_color", type, Color(Tokens.ACCENT, 0.3))
		theme.set_stylebox("normal", type, clear())
		theme.set_stylebox("focus", type, clear())

static func add_buttons(theme: Theme, secondary: Color, high_contrast: bool) -> void:
	var outline := Color(1, 1, 1, 0.3) if high_contrast else Color.TRANSPARENT
	var width := 1 if high_contrast else 0
	var fills := {"normal": Tokens.FILL_BUTTON, "hover": Tokens.FILL_HOVER, "pressed": Tokens.FILL_PRESSED,
		"hover_pressed": Tokens.FILL_PRESSED, "disabled": Tokens.FILL_DISABLED}
	var ink := {"font_color": Tokens.INK, "font_hover_color": Tokens.INK, "font_pressed_color": Tokens.INK,
		"font_hover_pressed_color": Tokens.INK, "font_focus_color": Tokens.INK, "font_disabled_color": Tokens.TERTIARY}
	# The capsule (default): h 32, 13/590.
	button_type(theme, "Button", Fonts.style("Label"), 13, fills, ink, 14.0, 32.0, Tokens.CAPSULE, outline, width)
	theme.set_constant("h_separation", "Button", 6)
	button_type(theme, "Ghost", Fonts.style("Label"), 13,
		{"normal": Color.TRANSPARENT, "hover": Tokens.FILL_HOVER, "pressed": Tokens.FILL_PRESSED,
			"hover_pressed": Tokens.FILL_PRESSED, "disabled": Color.TRANSPARENT}, ink, 14.0, 32.0, Tokens.CAPSULE)
	# Small: h 28, 12/590.
	button_type(theme, "Small", Fonts.ui(590, 12), 12, fills, ink, 12.0, 28.0, Tokens.CAPSULE, outline, width)
	var accent := {"normal": Tokens.ACCENT, "hover": Tokens.ACCENT.lightened(0.08), "pressed": Tokens.ACCENT.darkened(0.08),
		"hover_pressed": Tokens.ACCENT.darkened(0.08), "disabled": Color(Tokens.ACCENT, 0.35)}
	var on_accent := {"font_color": Tokens.ACCENT_INK, "font_hover_color": Tokens.ACCENT_INK, "font_pressed_color": Tokens.ACCENT_INK,
		"font_hover_pressed_color": Tokens.ACCENT_INK, "font_focus_color": Tokens.ACCENT_INK, "font_disabled_color": Color(Tokens.ACCENT_INK, 0.6)}
	button_type(theme, "Primary", Fonts.style("Label"), 13, accent, on_accent, 14.0, 32.0, Tokens.CAPSULE)
	# A toast's action: Primary at 12/590; the toast makes it 24 tall.
	button_type(theme, "SmallPrimary", Fonts.ui(590, 12), 12, accent, on_accent, 10.0, 0.0, Tokens.CAPSULE, Color.TRANSPARENT, 0, 3.0)
	# Something waits on you (Approvals · N): a Ghost tinted orange, so the count is seen without being read.
	var needs := Tokens.resolve(Tokens.NEEDS_YOU)
	var needs_text := needs.lerp(Color.WHITE, 0.5)
	button_type(theme, "Attention", Fonts.style("Label"), 13,
		{"normal": Color(needs, 0.18), "hover": Color(needs, 0.26), "pressed": Color(needs, 0.32),
			"hover_pressed": Color(needs, 0.32), "disabled": Color.TRANSPARENT},
		{"font_color": needs_text, "font_hover_color": needs_text, "font_pressed_color": needs_text,
			"font_hover_pressed_color": needs_text, "font_focus_color": needs_text, "font_disabled_color": Tokens.TERTIARY},
		14.0, 32.0, Tokens.CAPSULE)
	# An opaque pill over scrolling content ("↓ Latest"), not glass: the popup fill, a hairline and a soft shadow.
	button_type(theme, "Floating", Fonts.ui(590, 12), 12, {}, ink, 12.0, 0.0, Tokens.CAPSULE)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var fill := Tokens.POPUP.lightened(0.08) if state.begins_with("hover") else Tokens.POPUP
		var pill := box(Color(fill, 0.96), Tokens.CAPSULE, 12.0, 0.0, Tokens.HAIRLINE, 1)
		pill.shadow_color = Color(0, 0, 0, 0.28)
		pill.shadow_size = 8
		pill.shadow_offset = Vector2(0, 2)
		theme.set_stylebox(state, "Floating", pill)
	# A whole-row button in a list (Kit.row_button): a rounded rectangle filled like a card at rest, so stacked
	# rows read as one list where capsules would read as separate pills.
	button_type(theme, "Row", Fonts.style("Label"), 13,
		{"normal": Tokens.FILL_CARD, "hover": Tokens.FILL_HOVER, "pressed": Tokens.FILL_PRESSED,
			"hover_pressed": Tokens.FILL_PRESSED, "disabled": Tokens.FILL_DISABLED}, ink, 0.0, 0.0, Tokens.RADIUS_CARD)
	var danger := Tokens.resolve(Tokens.FAILED)
	var danger_text := danger.lerp(Color.WHITE, 0.35)
	button_type(theme, "Destructive", Fonts.style("Label"), 13,
		{"normal": Tokens.FILL_BUTTON, "hover": Color(danger, 0.18), "pressed": Color(danger, 0.26),
			"hover_pressed": Color(danger, 0.26), "disabled": Tokens.FILL_DISABLED},
		{"font_color": danger_text, "font_hover_color": danger_text, "font_pressed_color": danger_text,
			"font_hover_pressed_color": danger_text, "font_focus_color": danger_text, "font_disabled_color": Tokens.TERTIARY},
		14.0, 32.0, Tokens.CAPSULE, outline, width)
	# Segments: the selected one is filled by its track's slider (the Track's "slider" style, Kit.SegmentSlider), which
	# slides from one segment to the next; the others are quiet until hovered.
	button_type(theme, "Segment", Fonts.style("Label"), 13,
		{"normal": Color.TRANSPARENT, "hover": Tokens.FILL_BUTTON, "pressed": Color.TRANSPARENT,
			"hover_pressed": Color(1, 1, 1, 0.05), "disabled": Color.TRANSPARENT},
		{"font_color": secondary, "font_hover_color": Tokens.INK, "font_pressed_color": Tokens.INK,
			"font_hover_pressed_color": Tokens.INK, "font_focus_color": secondary, "font_disabled_color": Tokens.TERTIARY},
		14.0, 32.0, Tokens.CAPSULE)
	# Circles for single glyphs (‹ × ⤢ ↑ ?); Kit.icon_button sizes them.
	button_type(theme, "IconButton", Fonts.ui(590, 15), 15, fills, ink, 0.0, 0.0, Tokens.CAPSULE, outline, width)
	button_type(theme, "IconPrimary", Fonts.ui(590, 15), 15, accent, on_accent, 0.0, 0.0, Tokens.CAPSULE)
	button_type(theme, "IconGhost", Fonts.ui(590, 15), 15,
		{"normal": Color.TRANSPARENT, "hover": Tokens.FILL_HOVER, "pressed": Tokens.FILL_PRESSED,
			"hover_pressed": Tokens.FILL_PRESSED, "disabled": Color.TRANSPARENT},
		{"font_color": secondary, "font_hover_color": Tokens.INK, "font_pressed_color": Tokens.INK,
			"font_hover_pressed_color": Tokens.INK, "font_focus_color": Tokens.INK, "font_disabled_color": Tokens.TERTIARY},
		0.0, 0.0, Tokens.CAPSULE)
	# The chat's small inline actions (an event chip's "Approvals →", its Show, a code block's Copy): 24 tall at 12/590,
	# no fill until hovered; a link to a page in the accent, the others secondary.
	var inline_fills := {"normal": Color.TRANSPARENT, "hover": Tokens.FILL_HOVER, "pressed": Tokens.FILL_PRESSED,
		"hover_pressed": Tokens.FILL_PRESSED, "disabled": Color.TRANSPARENT}
	var link := Tokens.ACCENT.lerp(Color.WHITE, 0.1)
	button_type(theme, "InlineLink", Fonts.ui(590, 12), 12, inline_fills,
		{"font_color": link, "font_hover_color": link.lerp(Color.WHITE, 0.3), "font_pressed_color": link,
			"font_hover_pressed_color": link, "font_focus_color": link, "font_disabled_color": Tokens.TERTIARY},
		8.0, 24.0, Tokens.CAPSULE)
	button_type(theme, "InlineQuiet", Fonts.ui(590, 12), 12, inline_fills,
		{"font_color": secondary, "font_hover_color": Tokens.INK, "font_pressed_color": Tokens.INK,
			"font_hover_pressed_color": Tokens.INK, "font_focus_color": Tokens.INK, "font_disabled_color": Tokens.TERTIARY},
		8.0, 24.0, Tokens.CAPSULE)
	# The ornament's places and buttons: Segment, Ghost and Attention with less padding, so all the places fit in
	# the world's part of the window beside a docked window.
	for base in ["Segment", "Ghost", "Attention"]:
		var compact: String = "Ornament" + base
		theme.set_type_variation(compact, base)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			var style := theme.get_stylebox(state, base).duplicate() as StyleBox
			if state != "focus":
				style.content_margin_left = 10.0
				style.content_margin_right = 10.0
			theme.set_stylebox(state, compact, style)
	# The place you are at is the one selected thing the ornament shows, in the accent (ART_DIRECTION: primary actions,
	# the focus ring and the selected place): its slider is tinted (OrnamentTrack) and its name glacier blue.
	var here := Tokens.ACCENT.lerp(Color.WHITE, 0.25)
	theme.set_color("font_pressed_color", "OrnamentSegment", here)
	theme.set_color("font_hover_pressed_color", "OrnamentSegment", here)

## A button style. `height` is the button's designed height (32 for a capsule, 28 for Small): the vertical padding is
## what is left of it after the font's line height, so the height holds whatever font the system supplies (SF on
## macOS, where 13 px is 16 tall; another face on Linux, often a pixel or two taller). 0 leaves the height to the
## content, with `pad_v` of padding.
static func button_type(theme: Theme, type: String, font: Font, size: int, fills: Dictionary, colors: Dictionary,
		pad_h: float, height: float, radius: int, border: Color = Color.TRANSPARENT, border_width: int = 0,
		pad_v: float = 0.0) -> void:
	if height > 0.0:
		pad_v = maxf(0.0, (height - font.get_height(size)) * 0.5)
	if type != "Button":
		theme.set_type_variation(type, "Button")
	theme.set_font("font", type, font)
	theme.set_font_size("font_size", type, size)
	for state in fills:
		theme.set_stylebox(state, type, box(fills[state], radius, pad_h, pad_v, border, border_width if state != "disabled" else 0))
	var on_accent: bool = fills.get("normal", Color.TRANSPARENT) == Tokens.ACCENT
	theme.set_stylebox("focus", type, ring(radius, Color(Tokens.ACCENT_INK, 0.85) if on_accent else Color(Tokens.ACCENT, 0.9)))
	for item in colors:
		theme.set_color(item, type, colors[item])

static func add_panels(theme: Theme) -> void:
	# Containers draw nothing unless asked to.
	theme.set_stylebox("panel", "PanelContainer", clear())
	theme.set_stylebox("panel", "Panel", clear())
	var panels := {
		"Card": box(Tokens.FILL_CARD, Tokens.RADIUS_CARD, Tokens.CARD_PAD, Tokens.CARD_PAD),
		"Surface": box(Tokens.READING, Tokens.RADIUS_READING, 12, 12),
		"Bubble": box(Tokens.FILL_BUBBLE, Tokens.RADIUS_BUBBLE, 14, 9),
		"Track": box(Tokens.FILL_ROW, 18, 2, 2),
		"GlassPanel": clear(Tokens.PANEL_PAD_H, Tokens.PANEL_PAD_V),
		"GlassCapsule": clear(14, 0),
		# The bottom ornament: its places and buttons sit 6 inside the capsule.
		"GlassOrnament": clear(6, 6),
		# A capsule that is one big button: the button fills it and its content lays its own padding.
		"GlassButtonHolder": clear(),
		# A command in mono on a quiet fill (Kit.code_chip).
		"CodeChip": box(Tokens.FILL_BUTTON, 8, 8, 3),
	}
	# Fenced code in a chat reply: the opaque reader, with a slim top row for its language and Copy.
	var code := box(Tokens.READING, Tokens.RADIUS_READING, 12, 0)
	code.content_margin_top = 4
	code.content_margin_bottom = 10
	code.content_margin_right = 6
	panels["CodeBlock"] = code
	var composer := box(Tokens.FILL_COMPOSER, Tokens.RADIUS_COMPOSER, 0, 0, Tokens.HAIRLINE, 1)
	composer.content_margin_left = 16
	composer.content_margin_top = 10
	composer.content_margin_right = 8
	composer.content_margin_bottom = 8
	panels["ComposerBox"] = composer
	# While its field has focus the box's hairline brightens (the field itself is bare).
	var lit := composer.duplicate() as StyleBoxFlat
	lit.border_color = Color(1, 1, 1, 0.28)
	panels["ComposerBoxFocus"] = lit
	var keycap := box(Tokens.FILL_KEYCAP, Tokens.RADIUS_KEYCAP, 7, 2, Color(1, 1, 1, 0.20), 1)
	keycap.border_width_bottom = 2
	panels["Keycap"] = keycap
	for type in panels:
		theme.set_type_variation(type, "PanelContainer")
		theme.set_stylebox("panel", type, panels[type])
	# A segmented control's selection, drawn by its track under the segments (Kit.SegmentSlider).
	theme.set_stylebox("slider", "Track", box(Tokens.FILL_SELECTED, Tokens.CAPSULE))
	theme.set_type_variation("OrnamentTrack", "Track")
	theme.set_stylebox("slider", "OrnamentTrack", box(Color(Tokens.ACCENT, 0.2), Tokens.CAPSULE))

static func add_text_fields(theme: Theme, secondary: Color) -> void:
	for type in ["TextEdit", "LineEdit"]:
		theme.set_font("font", type, Fonts.style("Body"))
		theme.set_font_size("font_size", type, 14)
		theme.set_stylebox("normal", type, box(Tokens.FILL_COMPOSER, Tokens.RADIUS_READING, 12, 8, Tokens.HAIRLINE, 1))
		theme.set_stylebox("read_only", type, box(Tokens.FILL_DISABLED, Tokens.RADIUS_READING, 12, 8, Tokens.HAIRLINE, 1))
		theme.set_stylebox("focus", type, ring(Tokens.RADIUS_READING))
		theme.set_color("font_color", type, Tokens.INK)
		theme.set_color("font_placeholder_color", type, Tokens.TERTIARY)
		theme.set_color("caret_color", type, Tokens.ACCENT)
		theme.set_color("selection_color", type, Color(Tokens.ACCENT, 0.3))
	theme.set_color("font_readonly_color", "TextEdit", secondary)
	theme.set_color("font_uneditable_color", "LineEdit", secondary)
	theme.set_constant("line_spacing", "TextEdit", Fonts.line_spacing("Body"))
	# A chat composer: the ComposerBox around it draws the field, so the field itself is bare.
	theme.set_type_variation("ComposerInput", "TextEdit")
	theme.set_font("font", "ComposerInput", Fonts.style("Chat"))
	theme.set_font_size("font_size", "ComposerInput", Tokens.TYPE["Chat"][0])
	theme.set_constant("line_spacing", "ComposerInput", Fonts.line_spacing("Chat"))
	for state in ["normal", "focus", "read_only"]:
		theme.set_stylebox(state, "ComposerInput", clear())
	theme.set_color("font_readonly_color", "ComposerInput", Tokens.INK)

## Every reader (CodeEdit) is opaque in every state, so the world never shows through dense text.
static func add_readers(theme: Theme) -> void:
	var reading := box(Tokens.READING, Tokens.RADIUS_READING, 12, 12)
	theme.set_stylebox("normal", "CodeEdit", reading)
	theme.set_stylebox("read_only", "CodeEdit", reading)
	# Drawn over the reading surface, under the text: still opaque, with the keyboard ring on its edge.
	var focused := box(Tokens.READING, Tokens.RADIUS_READING, 12, 12, Color(Tokens.ACCENT, 0.9), 2)
	theme.set_stylebox("focus", "CodeEdit", focused)
	theme.set_font("font", "CodeEdit", Fonts.mono())
	theme.set_font_size("font_size", "CodeEdit", Tokens.TYPE["Mono"][0])
	theme.set_constant("line_spacing", "CodeEdit", Fonts.line_spacing("Mono"))
	theme.set_color("font_color", "CodeEdit", Color(Tokens.INK, 0.92))
	theme.set_color("font_readonly_color", "CodeEdit", Color(Tokens.INK, 0.92))
	theme.set_color("line_number_color", "CodeEdit", Tokens.TERTIARY)
	theme.set_color("current_line_color", "CodeEdit", Color.TRANSPARENT)
	theme.set_color("selection_color", "CodeEdit", Color(Tokens.ACCENT, 0.3))
	theme.set_color("caret_color", "CodeEdit", Tokens.ACCENT)

static func add_scrolling(theme: Theme) -> void:
	theme.set_stylebox("panel", "ScrollContainer", clear())
	theme.set_stylebox("focus", "ScrollContainer", clear())
	theme.set_constant("scrollbar_h_separation", "ScrollContainer", 6)
	theme.set_constant("scrollbar_v_separation", "ScrollContainer", 6)
	# Content fades out under the edge it scrolls past (with scroll_hint_mode on the container).
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.28))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var hint := GradientTexture2D.new()
	hint.gradient = fade
	hint.fill_from = Vector2(0, 0)
	hint.fill_to = Vector2(0, 1)
	hint.width = 4
	hint.height = 28
	theme.set_icon("scroll_hint_vertical", "ScrollContainer", hint)
	theme.set_color("scroll_hint_vertical_color", "ScrollContainer", Tokens.GLASS_TINT)
	# Thin capsule grabbers on an empty track.
	for type in ["VScrollBar", "HScrollBar"]:
		var vertical: bool = type == "VScrollBar"
		var track := clear(3.0 if vertical else 0.0, 0.0 if vertical else 3.0)
		theme.set_stylebox("scroll", type, track)
		theme.set_stylebox("scroll_focus", type, track)
		theme.set_stylebox("grabber", type, box(Color(1, 1, 1, 0.22), Tokens.CAPSULE))
		theme.set_stylebox("grabber_highlight", type, box(Color(1, 1, 1, 0.36), Tokens.CAPSULE))
		theme.set_stylebox("grabber_pressed", type, box(Color(1, 1, 1, 0.45), Tokens.CAPSULE))

static func add_popups(theme: Theme) -> void:
	theme.set_type_variation("TooltipPanel", "PopupPanel")
	theme.set_stylebox("panel", "TooltipPanel", box(Color(Tokens.POPUP, 0.94), 8, 8, 5))
	theme.set_stylebox("panel", "PopupMenu", box(Color(Tokens.POPUP, 0.96), 10, 6, 6))
	theme.set_stylebox("hover", "PopupMenu", box(Tokens.FILL_HOVER, 6, 8, 4))
	theme.set_font("font", "PopupMenu", Fonts.style("Callout"))
	theme.set_font_size("font_size", "PopupMenu", 13)
	theme.set_color("font_color", "PopupMenu", Tokens.INK)
	theme.set_color("font_hover_color", "PopupMenu", Tokens.INK)
	theme.set_color("font_disabled_color", "PopupMenu", Tokens.TERTIARY)
	theme.set_color("font_accelerator_color", "PopupMenu", Tokens.TERTIARY)
