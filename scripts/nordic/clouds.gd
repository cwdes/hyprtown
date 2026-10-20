extends RefCounted
## The Nordic sky's drifting low cloud (LOOK_PLAYBOOK action 22): torn scud under the overcast, one field shared by
## everything that shows it, so they move together:
##   - the sky (shaders/nordic_sky.gdshader) draws it where the eye's ray meets its deck;
##   - the sea (shaders/nordic_sea.gdshader) mirrors it, from the water's own point along the mirrored ray;
##   - the sky display (shaders/nordic_sky_display.gdshader veil(); DECISIONS 85, 87) is veiled by the cloud the eye
##     sees through each of its points, so the wisps that cross it are these clouds.
## The field is a cloud map (two channels of seamless noise, made once from fixed seeds) laid on a level deck at HEIGHT,
## the sky display's own height, stretched along the world's wind (shaders/nordic_wind.gdshaderinc) and carried along it
## at SPEED. shaders/nordic_clouds.gdshaderinc samples it on the GPU; cover() below is the same sum on the CPU (tests
## read how often the display is veiled through it). The clock is one global shader uniform (`nordic_cloud_time`) and
## so is the eye (`nordic_eye`, which the sky's shader cannot read without its radiance being redrawn every frame), both
## set by the sky display (scripts/nordic/sky_display.gd) each frame; project.godot declares them.

## The deck's height (m over the sea): the sky display's centre, so the cloud the eye sees at the display is at it.
const HEIGHT := 215.0
## Downwind (x east, z south), as nordic_wind.gdshaderinc's NORDIC_WIND, and the cloud's speed along it (m/s).
const WIND := Vector2(0.7071, -0.7071)
const SPEED := 9.0
## How many metres one repeat of the map spans along the wind and across it (so the scud is drawn out downwind).
const SPAN := Vector2(2800.0, 1800.0)
## The finer channel's repeats per map repeat, its offset, and how much it tears the coarse one's edge.
const DETAIL := 5.5
const DETAIL_OFFSET := Vector2(0.37, 0.61)
const TEAR := 0.45
## The coarse shapes' threshold: under COVER_LO clear sky, over COVER_HI the cloud's dense heart.
const COVER_LO := 0.55
const COVER_HI := 0.86
## The detail channel drifts a little through the coarse one (as a fraction of SPEED), so the scud changes shape as it
## goes rather than sliding like a decal.
const EVOLVE := 0.35
## Spells of scud and of clearer sky: the finer channel read at SPELL of the map's size (so a spell is a few kilometres
## long and passes in some minutes), cloud only where it is over SPELL_LO, all of it over SPELL_HI.
const SPELL := 0.22
const SPELL_OFFSET := Vector2(0.13, 0.77)
const SPELL_LO := 0.4
const SPELL_HI := 0.6
const SIZE := 256

static var _image: Image
static var _texture: ImageTexture

static func clear_caches() -> void:
	_image = null
	_texture = null

## The map: r the coarse shapes, g the finer tearing, both seamless (RG8, linear).
static func image() -> Image:
	if _image:
		return _image
	var channels: Array[Image] = []
	for seed_value in [517, 523]:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.seed = seed_value
		noise.frequency = 0.012 if seed_value == 517 else 0.02
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = 4
		noise.fractal_gain = 0.5
		var layer := noise.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
		layer.convert(Image.FORMAT_L8)
		channels.append(layer)
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 2)
	var r := channels[0].get_data()
	var g := channels[1].get_data()
	for i in SIZE * SIZE:
		data[i * 2] = r[i]
		data[i * 2 + 1] = g[i]
	_image = Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RG8, data)
	return _image

## The map as a texture, with mipmaps (the far deck is sampled small).
static func texture() -> ImageTexture:
	if _texture:
		return _texture
	var with_mips := image().duplicate() as Image
	with_mips.generate_mipmaps()
	_texture = ImageTexture.create_from_image(with_mips)
	return _texture

## The map at `uv` (repeats), bilinear as the GPU samples its finest level: Vector2(r, g).
static func sample(uv: Vector2) -> Vector2:
	var map := image()
	var x := uv.x * SIZE - 0.5
	var y := uv.y * SIZE - 0.5
	var x0 := floori(x)
	var y0 := floori(y)
	var fx := x - x0
	var fy := y - y0
	var result := Vector2.ZERO
	for corner in 4:
		var cx := posmod(x0 + (corner & 1), SIZE)
		var cy := posmod(y0 + (corner >> 1), SIZE)
		var w := (fx if corner & 1 else 1.0 - fx) * (fy if corner >> 1 else 1.0 - fy)
		var c := map.get_pixel(cx, cy)
		result += Vector2(c.r, c.g) * w
	return result

## How cloudy the deck is over `p` (world x, z) at clock `seconds`: 0 clear, 1 a dense heart. As
## nordic_clouds.gdshaderinc's nordic_cloud().
static func cover(p: Vector2, seconds: float) -> float:
	var across := Vector2(-WIND.y, WIND.x)
	var q := p - WIND * SPEED * seconds
	var f := Vector2(q.dot(WIND), q.dot(across)) / SPAN
	var base := sample(f).x
	var e := p - WIND * SPEED * (1.0 + EVOLVE) * seconds
	var fe := Vector2(e.dot(WIND), e.dot(across)) / SPAN
	var detail := sample(fe * DETAIL + DETAIL_OFFSET).y
	var spell := smoothstep(SPELL_LO, SPELL_HI, sample(f * SPELL + SPELL_OFFSET).y)
	return smoothstep(COVER_LO, COVER_HI, base + (detail - 0.5) * TEAR) * spell

## How much cloud the ray from `origin` along `direction` meets at the deck (as nordic_cloud_ray()), shown in the
## distance only, faded into the haze; 0 for a ray that never rises to it.
static func along_ray(origin: Vector3, direction: Vector3, seconds: float) -> float:
	var d := direction.normalized()
	var rise := HEIGHT - origin.y
	if d.y < 0.003 or rise <= 0.0:
		return 0.0
	var t := rise / d.y
	var hit := Vector2(origin.x, origin.z) + Vector2(d.x, d.z) * t
	return cover(hit, seconds) * smoothstep(NEAR_BEGIN, NEAR_END, t) * (1.0 - smoothstep(FADE_BEGIN, FADE_END, t))

## The deck shows only from NEAR_BEGIN to NEAR_END (m) along the ray on (scud is seen in the distance, low in the sky; a
## plane overhead reads as a pasted sheet), and fades into the haze from FADE_BEGIN to FADE_END.
const NEAR_BEGIN := 250.0
const NEAR_END := 600.0
const FADE_BEGIN := 1800.0
const FADE_END := 6000.0
