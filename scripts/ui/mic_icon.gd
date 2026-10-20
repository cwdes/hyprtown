extends Control
## A microphone drawn in lines (the interface's typeface has no such glyph): the push-to-talk button's face and the
## voice bar's mark. While the microphone is really open (`live`), it fills with the accent and a ring around it
## grows with the sound the microphone hears (`level`), so it moves only when there is sound; otherwise it is still.
const Tokens = preload("res://scripts/ui/tokens.gd")

var live := false:
	set(value):
		live = value
		queue_redraw()
var level := 0.0:
	set(value):
		level = clampf(value, 0.0, 1.0)
		if live:
			queue_redraw()
var tone: Color = Tokens.SECONDARY:
	set(value):
		tone = value
		queue_redraw()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(18, 18)

func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size * 0.5
	var ink: Color = Tokens.resolve(Tokens.ACCENT) if live else Tokens.resolve(tone)
	if live and level > 0.01:
		# The ring: up to the control's edge at full voice.
		var reach := s * (0.32 + 0.18 * sqrt(level))
		draw_circle(c, reach, Color(ink, 0.18))
	var head := Rect2(c.x - s * 0.14, c.y - s * 0.36, s * 0.28, s * 0.44)
	var body := StyleBoxFlat.new()
	body.bg_color = ink if live else Color(0, 0, 0, 0)
	body.border_color = ink
	body.set_border_width_all(maxi(1, int(s * 0.07)))
	body.set_corner_radius_all(int(s * 0.14))
	body.corner_detail = 6
	draw_style_box(body, head)
	var width := maxf(1.2, s * 0.07)
	draw_arc(c + Vector2(0, -s * 0.04), s * 0.24, 0.0, PI, 16, ink, width, true)
	draw_line(c + Vector2(0, s * 0.2), c + Vector2(0, s * 0.34), ink, width, true)
	draw_line(c + Vector2(-s * 0.12, s * 0.34), c + Vector2(s * 0.12, s * 0.34), ink, width, true)
