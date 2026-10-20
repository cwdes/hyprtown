extends Node
## The Nordic world's one wind and one swell, on the CPU (docs/research/case_studies_life.md, action 2: "one wind for
## every sense"). shaders/nordic_wind.gdshaderinc is the GPU's copy: the trees and the heath sway in its gusts
## (nordic_flora.gdshaderinc), the mist drifts along it, the sea's cat's-paws darken where a gust crosses the water,
## and the foam round every pile breathes with its swell. gust() and swell() here are the same sums, term for term
## (tests/nordic_wind_test.gd reads the shader's numbers and checks they match), so what you hear and what heels the
## boat follow the gust you see crossing the heath.
##
## One clock for both: the shaders read the global uniform `nordic_time` (project.godot), never their own TIME (which
## drifts from the engine's time and wraps at the project's rollover), and this node, added to the world's Environment
## by scripts/world.gd, sets it every frame from `time`. Everything that follows the wind on the CPU (the ambience, the
## moored boat, the gulls) reads `time` too. It advances with the engine's (scaled) frame time, so a still render
## (tools/shot.gd --still: Engine.time_scale 0) holds the wind, as it held TIME.
##
## Nature only: the wind and the swell stand for nothing the runtime does.

## Toward the north-east (x east, z south: north is -z), as NORDIC_WIND; gusts travel along it at GUST_SPEED (m/s).
const WIND := Vector2(0.7071, -0.7071)
const GUST_SPEED := 6.0
## Where the swell comes from (the open sea in the east, a little south), as the sea's `swell_from`.
const SWELL_FROM := Vector2(0.93, 0.37)
## The clock wraps here (seconds): a float on the GPU keeps a smooth gust to well past it, and the jump is once an hour,
## as Godot's own TIME jumps at its rollover.
const ROLLOVER := 3600.0
## How high the swell lifts and drops what floats (metres from crest to trough at a swell of 0 to 1): the foam ring's
## swell on the piles is a few centimetres of wash; a small boat in the lee rides about this much.
const SWELL_HEIGHT := 0.16

## The world's clock (seconds, wrapped at ROLLOVER): the shaders' `nordic_time`.
static var time := 0.0
## How stormy the weather makes the wind (0 calm .. 1): the shaders' `nordic_weather.w`, set with the rest of the
## weather by scripts/nordic/weather.gd. The gusts come as often, stronger and with shorter lulls.
static var storm := 0.0

func _init() -> void:
	name = "Wind"

func _enter_tree() -> void:
	publish()

func _process(delta: float) -> void:
	advance(delta)

## Moves the clock on by `seconds` and tells the shaders.
static func advance(seconds: float) -> void:
	time = fposmod(time + seconds, ROLLOVER)
	publish()

## Sets the clock (a render or a test picks its moment).
static func set_time(seconds: float) -> void:
	time = fposmod(seconds, ROLLOVER)
	publish()

static func publish() -> void:
	RenderingServer.global_shader_parameter_set("nordic_time", time)

## How gusty it is at `p` (world x, z) at clock `t`: 0 in a lull, 1 in a gust (up to 1.4 in a storm: `storm`).
## nordic_gust(), term for term: broad bands a hundred-odd metres apart, bent and broken across the wind, about 20 to
## 25 s apart at any one place.
static func gust(p: Vector2, t: float) -> float:
	var across_wind := Vector2(-WIND.y, WIND.x)
	var along := p.dot(WIND) - t * GUST_SPEED
	var across := p.dot(across_wind)
	var w := sin(along * 0.045 + 1.7 * sin(across * 0.031)) * 0.6 \
		+ sin(along * 0.11 + across * 0.07 + 0.8 * sin(along * 0.02)) * 0.4
	return smoothstep(-0.25 - 0.35 * storm, 0.9, w) * (1.0 + 0.4 * storm)

## The gust at `p` now.
static func gust_now(p: Vector2) -> float:
	return gust(p, time)

## The wind's speed at `p` (m/s) at clock `t`: a fresh breeze in a lull rising to a strong one in a gust. The shaders
## scale their sway by mix(0.55, 1.6, gust); this is the same swing on a scale of metres per second.
static func speed(p: Vector2, t: float) -> float:
	return lerpf(4.0, 11.0, gust(p, t))

## The swell at `p` (world x, z) at clock `t`, 0 in a trough to 1 on a crest: nordic_swell(), the long, slow swell the
## foam round every pile and the wet strip on it breathe with (a 5.7 s swell from SWELL_FROM, about 10 m from crest to
## crest, and a slower cross swell under it).
static func swell(p: Vector2, t: float) -> float:
	var main := sin(t * 1.1 + p.dot(SWELL_FROM) * 0.6) * 0.5 + 0.5
	var cross := sin(t * 0.63 + p.dot(Vector2(-SWELL_FROM.y, SWELL_FROM.x)) * 0.9) * 0.5 + 0.5
	return main * 0.7 + cross * 0.3

## The water's height at `p` over its rest level (metres) at clock `t`: the swell as a heave, centred on 0.
static func water_height(p: Vector2, t: float) -> float:
	return (swell(p, t) - 0.5) * SWELL_HEIGHT
