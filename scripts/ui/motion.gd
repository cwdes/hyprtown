extends RefCounted
## Motion for the interface: brief, purposeful and optional. Apple's spring as a tween curve, and the
## few entrances the interface uses. With Reduce Motion on (the "?" sheet's Motion setting, else the system's),
## movement and scaling become plain fades.
## Animation here is presentation only; it never stands for work the runtime has not reported.
const Tokens = preload("res://scripts/ui/tokens.gd")
const Settings = preload("res://scripts/ui/settings.gd")

## Tests can force Reduce Motion on (1) or off (0); -1 follows the setting.
static var forced := -1

static func reduced() -> bool:
	if forced >= 0:
		return forced == 1
	return Settings.reduced_motion()

## SwiftUI's spring as an easing curve: `t` is a tween's linear progress (0..1) over `length` seconds.
## Use it with PropertyTweener.set_custom_interpolator(Motion.spring.bind(duration, bounce, length));
## `length` of about 1.4 x `duration` lets the spring settle.
static func spring(t: float, duration: float = 0.5, bounce: float = 0.0, length: float = 0.7) -> float:
	var s := t * length
	var omega := TAU / duration
	var zeta := 1.0 - bounce
	if zeta >= 1.0:
		return 1.0 - exp(-omega * s) * (1.0 + omega * s)
	var damped := omega * sqrt(1.0 - zeta * zeta)
	return 1.0 - exp(-zeta * omega * s) * (cos(damped * s) + zeta * omega / damped * sin(damped * s))

## Fades a node's alpha to `to`.
static func fade(node: CanvasItem, to: float, duration: float = Tokens.MOTION_FADE, delay: float = 0.0) -> Tween:
	var tween := node.create_tween()
	tween.tween_property(node, "modulate:a", to, duration).set_delay(delay).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	return tween

## Grows a control in from `from_scale` around `pivot` (a ratio of its size) with a slight overshoot,
## as a new chat message does. Containers own position, so only scale and alpha move.
static func pop_in(node: Control, from_scale: float = 0.92, pivot: Vector2 = Vector2(1, 1), duration: float = Tokens.MOTION_ENTER) -> Tween:
	node.pivot_offset_ratio = pivot
	node.modulate.a = 0.0
	var tween := node.create_tween().set_parallel(true)
	if reduced():
		node.scale = Vector2.ONE
		tween.tween_property(node, "modulate:a", 1.0, Tokens.MOTION_REDUCED_FADE)
		return tween
	node.scale = Vector2.ONE * from_scale
	tween.tween_property(node, "scale", Vector2.ONE, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "modulate:a", 1.0, duration * 0.5)
	return tween

## Slides a freely placed control (a toast, a prompt) in from `dy` above its place while it fades in.
static func slide_in(node: Control, dy: float = -8.0, duration: float = Tokens.MOTION_FADE) -> Tween:
	var target := node.position.y
	node.modulate.a = 0.0
	var tween := node.create_tween().set_parallel(true)
	if not reduced():
		node.position.y = target + dy
		tween.tween_property(node, "position:y", target, duration).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "modulate:a", 1.0, duration)
	return tween
