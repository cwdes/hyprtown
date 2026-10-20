extends Node
## A room's ambient light, kept right for the quality in use (scripts/nordic/quality.gd's presets; F9 changes it while the
## game runs). Without global illumination (Fast, High) every surface takes the open sky's ambient light, so a room
## under a roof is lit as brightly as the deck outside before any lamp: there its reflection probes (Kit.reflections())
## give it an indoor ambient instead, the overcast's cool light at a fraction of the sky's. With SDFGI (Ultra) the
## cascades light the room from its windows and its own bounced light, and a probe's ambient would replace that, so
## there they give none. Checked twice a second; nothing changes between.
var probes: Array[ReflectionProbe] = []
var _wait := 0.0
var _global := -1

func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 0.5
	var world := get_viewport().find_world_3d() if is_inside_tree() else null
	var environment: Environment = world.environment if world != null else null
	var global := 1 if environment != null and environment.sdfgi_enabled else 0
	if global == _global:
		return
	_global = global
	for probe in probes:
		if is_instance_valid(probe):
			probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED if global == 1 else ReflectionProbe.AMBIENT_COLOR

## Whether the room's probes give it their indoor ambient now (no global illumination in use).
func indoor() -> bool:
	return _global == 0
