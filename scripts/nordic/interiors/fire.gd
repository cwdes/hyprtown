extends RefCounted
## A fire's breath, on the CPU (docs/research/case_studies_life.md, action 5): shaders/nordic_fire.gdshader's
## fire_flicker(), term for term (tests/nordic_life_test.gd compares them), on the world's clock (scripts/nordic/
## wind.gd `time`, the shaders' `nordic_time`), so a fire's light rises and falls with its flames rather than on a beat
## of its own. And the glow a fire throws up the concrete over its opening: a short warm spot aimed up the wall, breathing
## with it. Ambient motion, like water: a fire stands for nothing.
const Wind = preload("res://scripts/nordic/wind.gd")

## 1 on average, about ±0.25 at most.
static func flicker(t: float, s: float) -> float:
	return 1.0 + 0.10 * sin(t * 7.1 + s) + 0.07 * sin(t * 12.7 + 1.3 + s * 2.0) + 0.06 * sin(t * 3.3 + s * 0.7) \
		+ 0.04 * sin(t * 19.3 + s * 3.1)

## The breath now.
static func now() -> float:
	return flicker(Wind.time, 0.0)

## A warm glow thrown up the wall over a fire at `at` (in `parent`'s frame), whose room is toward -Z and whose wall is
## behind it (+Z): a narrow spot low in front of the opening, aimed up and back at the concrete over it, no shadows.
static func glow(parent: Node3D, at: Vector3, energy: float, reach: float, out := 0.35) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.name = "FireGlow"
	light.position = at + Vector3(0.0, 0.1, -out)
	light.basis = Basis.looking_at(Vector3(0.0, 1.0, out * 1.6).normalized(), Vector3.BACK)
	parent.add_child(light)
	light.light_color = Color(1.0, 0.56, 0.26)
	light.light_energy = energy
	light.light_specular = 0.2
	light.spot_range = reach
	light.spot_angle = 38.0
	light.spot_angle_attenuation = 1.6
	light.spot_attenuation = 1.2
	light.shadow_enabled = false
	light.set_meta("energy", energy)
	return light
