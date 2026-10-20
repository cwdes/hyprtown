extends RefCounted
## The world's light and air: soft overcast by default, dusk as a mood (ART_DIRECTION.md: "Default light: soft
## overcast. Dusk, rain and fog are moods"). It takes the graphics qualities from scripts/nordic/quality.gd
## (Quality.preset, Quality.set_quality, Quality.tune_rendering) with its own keys laid over them (QUALITY_KEYS).
##   NordicLight.apply(world, options := {})    adds `Atmosphere` (WorldEnvironment) and `Sun`, in the default light
##   NordicLight.set_light(world, light)        switches a built or baked world to another light, in place
##   NordicLight.set_quality(world, options)    Quality.set_quality (with QUALITY_KEYS), then what the light keeps
##                                              its own way
##   NordicLight.quality_options(options)       a preset's options with the world's own keys (QUALITY_KEYS)
## Every light-dependent uniform of the shaders (the sky, the sea, the rock's wetness, the falls) and the lamps' share
## of their energy are in LIGHTS.
const Quality = preload("res://scripts/nordic/quality.gd")
const Forest = preload("res://scripts/nordic/forest.gd")
const Probes = preload("res://scripts/nordic/probes.gd")
const Clouds = preload("res://scripts/nordic/clouds.gd")

## Keys: where the sun is (`sun_azimuth` degrees from north toward east, `sun_elevation` degrees) and its colour and
## energy; which Poly Haven panorama the sky is (assets/manifest.json) and how it is tinted; the Environment's ambient,
## tone mapping, glow and fog (with height mist); `shaders` lays uniforms over shader paths;
## `lamps` is the share of their own energy at which the boardwalks' and decks' lamps shine and `lamp_reach` how far
## they reach as a share of their own range (further at dusk, so their pools join along a boardwalk); `windows` the
## buildings' own lights inside
## (`InteriorLight_*`) and their glowing panes; `rooms` the furnished rooms' lights by kind
## (scripts/nordic/interiors/interior_kit.gd room_light(): "lamps", their lamps and ceiling lights; "sky", the sky's
## light in through the glass and the rooms' indoor ambient; "spill", their light falling out through the glass onto
## the decks, interior_kit.gd window_spill(); "window", the daylight through the glazing as area lights,
## interior_kit.gd window_light(); "glass", the glazing's glow seen from outside; "exposure", how many stops the
## picture's exposure rises while the eye is inside a room, interiors/exposure_zone.gd), so a lit room is the brightest,
## warmest thing in the frame in either light (LOOK_PLAYBOOK actions 1 and 2), lit by day from its glass and at dusk
## by its lamps.
## The fog is depth fog, not exponential: none at all to `fog_begin` metres, then rising to `fog_density` at `fog_end`
## (`fog_curve` the shape), so the islands stay crisp and dark in the water while the far fjord, the mountains and the
## open sea fade into the haze in layers (02, 03). The shade is the ambient's at every quality: the Nordic world runs
## without SDFGI (QUALITY_KEYS, DECISIONS 84).
const LIGHTS := {
	"overcast": {
		# Late afternoon under a low grey sky (02, 03, 04, 06): a pale sun lost in the cloud low in the south-west, so
		# the shadows are soft and the sky does most of the lighting. The sky is bright and cool, so the water mirrors a
		# luminous grey and the shade is airy rather than muddy, while the rock, the trees and the deep water stay dark:
		# no fog near, so their blacks stay crisp, and the far islands, the fjord's end and the mountains fade into
		# paler layers and bands of low cloud. The lamps and windows already lit, the only warm things in the frame.
		"sun_azimuth": 228.0,
		"sun_elevation": 21.0,
		"sun_color": Color("eee6dc"),
		# Half what it was (0.8) since the sky's light is shaped (`radiance_zenith`): the sky carries about 70% of the
		# light, as an overcast's does, and the soft shadows' dither shrinks with the sun's share (research/
		# light_atmosphere.md action 8). Its 10 degree disc stays: the lodge deck's patch of daylight under the roof
		# is that disc's penumbra (at 6 degrees the patch is gone).
		"sun_energy": 0.4,
		# Its highlight on the wet decks a soft sheen, not a blaze: the sun is lost in the cloud.
		"sun_specular": 0.15,
		"sun_angle": 10.0,
		"panorama": "overcast_soil_puresky",
		"sky_tint": Color("c4d0e2"),
		"sky_energy": 0.86,
		"panorama_saturation": 1.0,
		"sky_contrast": 1.6,
		"sky_mid": 1.0,
		"zenith_shade": 0.62,
		# The light from that sky (the radiance only: research/light_atmosphere.md action 7): a CIE overcast, the
		# zenith three times the horizon, over dark wet heath, rock and water, so tops are lit and undersides dark.
		"radiance_zenith": 3.0,
		# The shaped light's level (the radiance only, so the sky on screen keeps its brightness): with the zenith at
		# three times the horizon the land read frosty at 1.0; at 0.58 its medians sit by the references' and the hall's
		# windows outrank the falls (DECISIONS 119).
		"radiance_energy": 0.58,
		"ground_color": Color("5a5a50"),
		"ground_energy": 0.6,
		"sky_clamp": 1000.0,
		"haze_color": Color("a9b4c2"),
		"haze_amount": 0.6,
		# Torn low cloud drifting under the overcast (scripts/nordic/clouds.gd): slate grey, darker than the bright cloud
		# ceiling behind it.
		"cloud_tone": Color("7a8596"),
		"cloud_shade": 0.62,
		"cloud_amount": 1.0,
		"ambient_color": Color("a2afbe"),
		"ambient_energy": 0.66,
		# All of the ambient from the shaped sky (was 0.85): `ambient_color` lit every face alike from no direction.
		"ambient_sky": 1.0,
		"exposure": 1.0,
		"white": 6.0,
		"contrast": 1.42,
		# Glow as an energy-conserving bloom (research/light_atmosphere.md action 13): GLOW_BLEND_MODE_MIX with the
		# levels normalised (GLOW_LEVELS) and the whole picture in it (`glow_bloom` 1), mixed in at this share: a
		# faint photographic halo round every bright thing, no threshold's ring. Contrast is AgX's (`contrast`; the
		# grade's `grade_contrast` is 1).
		"glow_intensity": 0.04,
		"glow_bloom": 1.0,
		"glow_threshold": 1.0,
		"fog_color": Color("a4afbd"),
		"fog_energy": 1.0,
		"fog_sun_scatter": 0.02,
		"fog_density": 0.85,
		"fog_begin": 120.0,
		"fog_end": 2300.0,
		"fog_curve": 0.9,
		"fog_aerial": 0.55,
		"fog_height": 3.0,
		"fog_height_density": 0.015,
		# The air in the first hundred metres (research/light_atmosphere.md action 12): the volumetric fog's own density
		# (extinction per metre), lit by the sky and the sun, over its 96 m (volumetric_fog_length); beyond that it holds
		# what it reached, and the depth fog above takes over for the far layers.
		"near_haze": 0.0013,
		"saturation": 1.0,
		"grade_contrast": 1.0,
		# The grade (grade_lut()), tuned beside the references (research/light_atmosphere.md action 22): measured by
		# tone band (the five outdoor references against their views, the world only), their shade is warm brown (R-G
		# +5 to +9, B-G about -8 of 255) where ours was cool (-4, +3), and their middle tones more saturated; the shade
		# is taken half way toward them (it was a touch bluer), the light a touch warmer, the greens toward olive, and
		# the picture's saturation 0.94 to 1.
		"grade": {"shadows": Color(0.014, 0.0, -0.012), "highlights": Color(1.015, 1.0, 0.975), "olive": 0.35},
		"shaders": {
			"res://shaders/nordic_rock.gdshader": {"wetness": 0.6},
			"res://shaders/nordic_cliff.gdshader": {"wetness": 0.6, "sun_light": 0.0},
			"res://shaders/nordic_cliff_kit.gdshader": {"wetness": 0.6},
			"res://shaders/nordic_wet.gdshader": {"wetness": 0.55},
			"res://shaders/nordic_sea.gdshader": {"deep_color": Color("142a2e"), "shallow_color": Color("17322f"),
				"sun_glint": 0.15, "reflection_strength": 1.0, "reflection_streak": 0.09,
				"horizon_sheen": 0.45},
			"res://shaders/nordic_mist.gdshader": {"mist_color": Color("dde2e8"), "mist_shade": Color("aeb7c2"), "density": 0.72,
				"mist_lift": 0.4},
			"res://shaders/nordic_far.gdshader": {"cloud_color": Color("dde2e8"), "cloud_energy": 0.72, "plane_haze": Color("a4afbd")},
			"res://shaders/nordic_needles.gdshader": {"sky_transmission": Color("b4babd"), "crown_shading": 0.28},
			# The sky display: a deeper blue and more light against the bright grey sky, so it reads on it.
			"res://shaders/nordic_sky_display.gdshader": {"tint": Color("6fb8ff"), "energy": 4.0, "opacity": 0.92,
				"veil_strength": 1.0, "veil_color": Color("dfe3e9")},
			# The sky a raindrop on the glass shows, seen from inside (the weather's rain on the panes).
			"res://shaders/nordic_glass.gdshader": {"drop_sky": Color(0.62, 0.66, 0.72)},
		},
		"lamps": 0.75,
		"lamp_reach": 1.0,
		"windows": 2.5,
		"rooms": {"lamps": 2.2, "sky": 0.6, "spill": 1.2, "glass": 0.6, "window": 1.0, "exposure": 0.75},
	},
	"dusk": {
		# Blue hour after the sun has gone behind the fjord's wall: the sky a soft, cool slate blue, paling toward the
		# horizon, with only a trace of the sunset's warmth low in the north-west; no sunlight on the land, so nothing
		# is lit orange; the concrete and the rock a muted blue-grey, still readable; the water a blue-grey mirror; the
		# lamps and windows the only warm things in the frame and the brightest, and the mist pale against the water.
		"sun_azimuth": 302.0,
		"sun_elevation": 3.0,
		"sun_color": Color("ffc29a"),
		"sun_energy": 0.06,
		"sun_angle": 4.0,
		"panorama": "belfast_sunset_puresky",
		"sky_tint": Color("8fa5da"),
		"sky_energy": 0.58,
		"panorama_saturation": 0.25,
		"sky_contrast": 1.2,
		"sky_mid": 1.0,
		"zenith_shade": 0.8,
		# Blue hour's light: the twilight zenith a little brighter than the horizon away from the sunset, the ground
		# below a dark blue (research/light_atmosphere.md action 7).
		"radiance_zenith": 1.6,
		# The Belt of Venus over the open sea to the east-south-east, opposite the set sun, above the Earth's shadow.
		"venus_amount": 0.22,
		"earth_shadow": 0.25,
		"ground_color": Color("3a4560"),
		"ground_energy": 0.5,
		"sky_clamp": 1.4,
		"haze_color": Color("5a6b8c"),
		"haze_amount": 0.55,
		# The low cloud at blue hour: slate shapes against the paler sky, faint.
		"cloud_tone": Color("46526e"),
		"cloud_shade": 0.8,
		"cloud_amount": 0.6,
		"ambient_color": Color("5d6d8e"),
		"ambient_energy": 0.45,
		"ambient_sky": 0.85,
		"exposure": 1.35,
		"white": 5.0,
		"contrast": 1.34,
		"glow_intensity": 0.08,
		"glow_bloom": 1.0,
		"glow_threshold": 0.85,
		"fog_color": Color("52627f"),
		"fog_energy": 0.8,
		"fog_sun_scatter": 0.0,
		"fog_density": 0.85,
		"fog_begin": 110.0,
		"fog_end": 2000.0,
		"fog_curve": 0.85,
		"fog_aerial": 0.65,
		"fog_height": 3.0,
		# Cold air pooled in the channel at blue hour: the mist over the water denser than by day (0.025 before;
		# research/light_atmosphere.md action 12), still under the decks.
		"fog_height_density": 0.05,
		"near_haze": 0.0015,
		"saturation": 0.9,
		"grade_contrast": 1.0,
		# Blue hour's shade bluer still, the lamplight warmer, the greens a little toward olive.
		"grade": {"shadows": Color(-0.008, 0.0, 0.016), "highlights": Color(1.035, 1.0, 0.95), "olive": 0.25},
		"shaders": {
			"res://shaders/nordic_rock.gdshader": {"wetness": 0.65},
			"res://shaders/nordic_cliff.gdshader": {"wetness": 0.65, "sun_light": 1.0},
			"res://shaders/nordic_cliff_kit.gdshader": {"wetness": 0.65},
			"res://shaders/nordic_wet.gdshader": {"wetness": 0.7},
			# The lamps and windows drawn out into long streaks on the still evening water (03, 06).
			"res://shaders/nordic_sea.gdshader": {"deep_color": Color("0d1a24"), "shallow_color": Color("122228"),
				"sun_glint": 0.0, "reflection_strength": 1.0, "reflection_streak": 0.15,
				"horizon_sheen": 0.3},
			"res://shaders/nordic_mist.gdshader": {"mist_color": Color("7487a6"), "mist_shade": Color("566684"), "density": 0.62,
				"mist_lift": 0.5},
			"res://shaders/nordic_far.gdshader": {"cloud_color": Color("7487a6"), "cloud_energy": 0.5, "plane_haze": Color("52627f")},
			"res://shaders/nordic_needles.gdshader": {"sky_transmission": Color("5f6f8c"), "crown_shading": 0.12},
			# The sky display: paler and dimmer against the dark sky, so its glow doesn't blow out.
			"res://shaders/nordic_sky_display.gdshader": {"tint": Color("5aa8ff"), "energy": 2.0, "opacity": 0.88,
				"veil_strength": 0.0, "veil_color": Color("8a9ab8")},
			"res://shaders/nordic_glass.gdshader": {"drop_sky": Color(0.16, 0.2, 0.3)},
		},
		"lamps": 1.2,
		"lamp_reach": 1.45,
		"windows": 3.0,
		"rooms": {"lamps": 5.0, "sky": 0.2, "spill": 4.0, "glass": 0.7, "window": 0.0, "exposure": 0.0},
	},
}
const DEFAULT_LIGHT := "overcast"
## What the user sees each light called, in the "?" sheet, in this order.
const LIGHT_NAMES := {"overcast": "Overcast", "dusk": "Dusk"}

## The shaders whose panorama, sun and haze follow the light.
const SKY_SHADER := "res://shaders/nordic_sky.gdshader"
const SEA_SHADER := "res://shaders/nordic_sea.gdshader"
const FALLS_SHADER := "res://shaders/nordic_falls.gdshader"
const GLASS_SHADER := "res://shaders/nordic_glass.gdshader"
const CHURN_SHADER := "res://shaders/nordic_churn.gdshader"

static var _suns := {}
static var _resolutions := {}

static func light_name(light: String) -> String:
	return light if LIGHTS.has(light) else DEFAULT_LIGHT

static func light_values(light: String = DEFAULT_LIGHT, overrides: Dictionary = {}) -> Dictionary:
	var values: Dictionary = LIGHTS[light_name(light)].duplicate(true)
	for key in overrides:
		if values.get(key) is Dictionary and overrides[key] is Dictionary:
			(values[key] as Dictionary).merge(overrides[key], true)
		else:
			values[key] = overrides[key]
	return values

## Direction toward the sun.
static func sun_toward(v: Dictionary) -> Vector3:
	var azimuth := deg_to_rad(float(v["sun_azimuth"]))
	var elevation := deg_to_rad(float(v["sun_elevation"]))
	return Vector3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation))

## The panorama's file, at the resolution assets/manifest.json fetches it at.
static func panorama_path(name: String) -> String:
	if _resolutions.is_empty():
		var manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/manifest.json"))
		if manifest is Dictionary:
			_resolutions = (manifest as Dictionary).get("polyhaven", {}).get("hdris", {})
	return "res://assets/external/polyhaven/hdris/%s_%s.hdr" % [name, _resolutions.get(name, "4k")]

## Where a panorama's own sun is, as u across the image (0..1): the brightest patch, found once per panorama on a
## small copy.
static func panorama_sun_u(name: String) -> float:
	if _suns.has(name):
		return _suns[name]
	var u := 0.5
	var path := panorama_path(name)
	if ResourceLoader.exists(path):
		var texture: Texture2D = load(path)
		var image := texture.get_image()
		if image != null:
			if image.is_compressed():
				image.decompress()
			image.resize(256, 128, Image.INTERPOLATE_BILINEAR)
			var best := -1.0
			for y in 60:
				for x in 256:
					var c := image.get_pixel(x, y)
					var lum := c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
					if lum > best:
						best = lum
						u = (x + 0.5) / 256.0
	_suns[name] = u
	return u

## The turn that puts a panorama's sun at the light's azimuth (shaders/nordic_sky.gdshader's mapping).
static func panorama_turn(v: Dictionary) -> float:
	var u := panorama_sun_u(v["panorama"])
	return u - 0.5 - float(v["sun_azimuth"]) / 360.0

static func sky_material(v: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(SKY_SHADER)
	_sky_parameters(material, v)
	return material

static func _sky_parameters(material: ShaderMaterial, v: Dictionary) -> void:
	var path := panorama_path(v["panorama"])
	if ResourceLoader.exists(path):
		material.set_shader_parameter("panorama", load(path))
		material.set_shader_parameter("panorama_amount", 1.0)
	else:
		# Not fetched yet (python3 tools/fetch_assets.py): a plain overcast gradient.
		material.set_shader_parameter("panorama_amount", 0.0)
	material.set_shader_parameter("panorama_turn", panorama_turn(v))
	material.set_shader_parameter("sky_tint", v["sky_tint"])
	material.set_shader_parameter("sky_energy", v["sky_energy"])
	material.set_shader_parameter("panorama_saturation", v["panorama_saturation"])
	for key in ["sky_contrast", "sky_mid", "zenith_shade"]:
		material.set_shader_parameter(key, v[key])
	material.set_shader_parameter("haze_color", v["haze_color"])
	material.set_shader_parameter("haze_amount", v["haze_amount"])
	material.set_shader_parameter("sky_clamp", v.get("sky_clamp", 1000.0))
	# The light's own shape, in the radiance only (the sky shader's AT_CUBEMAP_PASS; research/light_atmosphere.md
	# action 7): 0 keeps the visible sky's shape.
	material.set_shader_parameter("radiance_zenith", float(v.get("radiance_zenith", 0.0)))
	material.set_shader_parameter("radiance_energy", float(v.get("radiance_energy", 1.0)))
	material.set_shader_parameter("ground_color", v.get("ground_color", Color(0.3, 0.3, 0.28)))
	material.set_shader_parameter("ground_energy", float(v.get("ground_energy", 0.15)))
	# The Belt of Venus at dusk, opposite the sun (research/light_atmosphere.md action 21).
	var anti_sun := -sun_toward(v)
	material.set_shader_parameter("venus_toward", Vector3(anti_sun.x, 0.0, anti_sun.z))
	material.set_shader_parameter("venus_amount", float(v.get("venus_amount", 0.0)))
	material.set_shader_parameter("earth_shadow", float(v.get("earth_shadow", 0.0)))
	_cloud_parameters(material, v)

## The low cloud (scripts/nordic/clouds.gd), as the sky and the sea draw it. Its map is laid on only in a running world
## (_cloud_map()): a made ImageTexture would otherwise be written into the saved atmosphere, pixel by pixel.
static func _cloud_parameters(material: ShaderMaterial, v: Dictionary) -> void:
	material.set_shader_parameter("cloud_tone", v.get("cloud_tone", Color.GRAY))
	material.set_shader_parameter("cloud_shade", float(v.get("cloud_shade", 1.0)))
	material.set_shader_parameter("cloud_amount", float(v.get("cloud_amount", 0.0)))

static func _light_environment(environment: Environment, v: Dictionary) -> void:
	environment.ambient_light_color = v["ambient_color"]
	environment.ambient_light_energy = v["ambient_energy"]
	environment.ambient_light_sky_contribution = v["ambient_sky"]
	environment.tonemap_exposure = v["exposure"]
	environment.tonemap_agx_white = v["white"]
	environment.tonemap_agx_contrast = v["contrast"]
	environment.glow_intensity = v["glow_intensity"]
	environment.glow_bloom = v["glow_bloom"]
	environment.glow_hdr_threshold = v["glow_threshold"]
	environment.fog_light_color = v["fog_color"]
	environment.fog_light_energy = v["fog_energy"]
	environment.fog_sun_scatter = v["fog_sun_scatter"]
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_density = v["fog_density"]
	environment.fog_depth_begin = v["fog_begin"]
	environment.fog_depth_end = v["fog_end"]
	environment.fog_depth_curve = v["fog_curve"]
	environment.fog_aerial_perspective = v["fog_aerial"]
	environment.fog_height = v["fog_height"]
	environment.fog_height_density = v["fog_height_density"]
	# The near haze: scripts/nordic/budget.gd fades it with the eye's height every frame, from this.
	environment.set_meta("near_haze", float(v.get("near_haze", 0.0)))
	environment.volumetric_fog_density = float(v.get("near_haze", 0.0))
	environment.adjustment_saturation = v["saturation"]
	environment.adjustment_contrast = v["grade_contrast"]

## The light's grade as a 3D lookup table (Environment.adjustment_color_correction, applied to the picture after the
## tone mapping, LOOK_PLAYBOOK action 5), made here from the light's `grade` rather than painted in an image editor, so
## it is reviewed as numbers and stays identity where they are zero: `shadows` is added to the dark half of the picture
## (fading out by mid-grey), `highlights` multiplies the bright half (fading in from mid-grey), and `olive` takes that
## share of a green's excess over red and blue toward yellow and grey. Subtle by design: a few levels of 255 at most.
## One table per grade, LUT_SIZE on a side.
const LUT_SIZE := 33
static var _luts := {}

static func grade_lut(grade: Dictionary) -> Texture3D:
	if grade.is_empty():
		return null
	var key := str(grade)
	if _luts.has(key):
		return _luts[key]
	var shadows: Color = grade.get("shadows", Color(0, 0, 0))
	var highlights: Color = grade.get("highlights", Color(1, 1, 1))
	var olive: float = grade.get("olive", 0.0)
	var layers: Array[Image] = []
	for b in LUT_SIZE:
		var layer := Image.create(LUT_SIZE, LUT_SIZE, false, Image.FORMAT_RGBH)
		for g in LUT_SIZE:
			for r in LUT_SIZE:
				# Godot samples the table at the colour itself (no half-texel offset), so texel i holds the grade of
				# the colour at its centre, (i + 0.5) / LUT_SIZE: an empty grade is then the identity.
				var c := (Vector3(r, g, b) + Vector3(0.5, 0.5, 0.5)) / float(LUT_SIZE)
				var luma := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var dark := 1.0 - smoothstep(0.0, 0.5, luma)
				var light := smoothstep(0.5, 1.0, luma)
				c += Vector3(shadows.r, shadows.g, shadows.b) * dark
				c *= Vector3(1, 1, 1).lerp(Vector3(highlights.r, highlights.g, highlights.b), light)
				var excess := c.y - maxf(c.x, c.z)
				if excess > 0.0:
					c += Vector3(0.6, -0.4, -0.1) * excess * olive
				layer.set_pixel(r, g, Color(clampf(c.x, 0, 1), clampf(c.y, 0, 1), clampf(c.z, 0, 1)))
		layers.append(layer)
	var lut := ImageTexture3D.new()
	lut.create(Image.FORMAT_RGBH, LUT_SIZE, LUT_SIZE, LUT_SIZE, false, layers)
	_luts[key] = lut
	return lut

static func _light_sun(sun: DirectionalLight3D, v: Dictionary) -> void:
	sun.basis = Basis.looking_at(-sun_toward(v))
	sun.light_color = v["sun_color"]
	sun.light_energy = v["sun_energy"]
	sun.light_specular = v.get("sun_specular", 1.0)
	sun.light_volumetric_fog_energy = 0.6

## What the Nordic light keeps its own way after a quality preset: overcast shadows are soft at every quality, and they
## reach over the islands from the lodge.
## Steps of the sea's reflection march for each quality (shaders/nordic_sea.gdshader): fewer at lower resolutions,
## where each covers more of the screen anyway.
const REFLECTION_STEPS := {"fast": 18, "high": 26, "ultra": 30}

## Keys the Nordic world lays over a quality preset (scripts/nordic/quality.gd's PRESETS). High is the fast setting (120 fps at 2560 by 1440); Ultra spends up to the owner's 60 fps on the picture
## (DECISIONS 113; LOOK_PLAYBOOK, "A budget for the Nordic world"):
## - Anti-aliasing: FSR 2 at a 3D scale of 1 (native, nothing upscaled) with its sharpener off (`sharpness` 2), no
##   MSAA, SMAA or TAA. Godot turns every soft shadow's filter kernel per pixel by interleaved gradient noise, and that
##   noise only changes from frame to frame (and so averages away) under TAA or FSR 2: without them it is a fixed
##   screen-space dither, the "grainy mesh" the owner saw on the lit deck and the sunlit interior walls, worst in the
##   overcast sun's wide (10 degree) PCSS penumbrae. MSAA 4x and SMAA (DECISIONS 84) left it whole. FSR 2 settles it
##   and keeps the detail of a still and, unlike TAA, of a walk (TAA kept 43% of MSAA's fine detail in a walk, FSR 2
##   67%); its price is a faint shimmer at the edges of swaying needles. DECISIONS 80's FSR 2 grain was most likely
##   its sharpener (Godot's default `fsr_sharpness` 0.2 is RCAS at 0.9), now off.
## - No SDFGI: its shade overrode the light's tuned ambient (overcast open ground and rock lifted by 10 to 30 of 255,
##   interiors washed orange, the dusk concrete twice as dark) and left blotched, stair-stepped bands on the fjord's
##   cliff and a glowing jamb where an interior light leaked through a wall; High's sky ambient and SSAO are the
##   tuned look (DECISIONS 84).
## - DECISIONS 101's cuts restored and passed: the sun's shadow map 4096, its soft filter Godot's soft-ultra (32 taps to
##   find the penumbra and 32 to filter it), the lamps' and rooms' shadows soft-high on a 4096 atlas, anisotropic
##   filtering 16x, SSAO at high and SSR both at full size.
## - The volumetric fog's grid 64 cells across and deep, as High's (the Ultra preset itself has 128): the near haze
##   and the falls' spray are smooth over metres, so the finer grid changed no pixel by more than three levels of 255,
##   and its froxels, each lit by every lamp and room light near it, cost 0.3 to 0.75 ms more (DECISIONS 124).
## Its rock, cliff, terrain and props (Mesher.with_lods) change level at half a pixel of error rather than Godot's one,
## so a far shore's outline doesn't shift as you walk (DECISIONS 82).
const QUALITY_KEYS := {"ultra": {"upscaler": "temporal", "render_scale": 1.0, "sharpness": 2.0, "taa": false,
	"msaa": Viewport.MSAA_DISABLED, "smaa": false, "sdfgi": false, "mesh_lod": 0.5, "shadow_atlas": 4096,
	"anisotropy": Viewport.ANISOTROPY_16X, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,
	"positional_filter": RenderingServer.SHADOW_QUALITY_SOFT_HIGH, "positional_atlas": 4096,
	"ssao_quality": RenderingServer.ENV_SSAO_QUALITY_HIGH, "ssao_half": false, "ssr_half": false, "fog_grid": 64}}

## The glow's levels at every quality (the Environment's glow_levels; normalised, so they are shares): Godot 4.6's
## defaults, a tight halo, for the Mix bloom (LIGHTS' `glow_*`; research/light_atmosphere.md action 13).
const GLOW_LEVELS := [0.0, 0.8, 0.4, 0.1, 0.0, 0.0, 0.0]

## `options` with the Nordic world's own keys for its quality laid under it (keys the caller passes win).
static func quality_options(options: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {"glow_levels": GLOW_LEVELS}
	result.merge(QUALITY_KEYS.get(str(options.get("quality", "fast")), {}), true)
	result.merge(options, true)
	return result

static func _quality_sea(world: Node, quality: String) -> void:
	for material in Quality.shader_materials(world):
		if material.shader.resource_path == SEA_SHADER:
			material.set_shader_parameter("reflection_steps", REFLECTION_STEPS.get(quality, 26))

## The sun's softness for the quality `q`; a `sun_angle` or `sun_blur` key in `q` lays another over the light's, for
## trying one (DECISIONS 113 tried the overcast sun as plain PCF: angle 0, softness from the blur).
static func _quality_sun(sun: DirectionalLight3D, v: Dictionary, q: Dictionary) -> void:
	sun.light_angular_distance = float(v["sun_angle"]) if q.get("soft_sun", false) else minf(float(v["sun_angle"]), 1.5)
	if q.has("sun_angle"):
		sun.light_angular_distance = float(q["sun_angle"])
	if q.has("sun_blur"):
		sun.shadow_blur = float(q["sun_blur"])
	sun.directional_shadow_max_distance = maxf(float(q.get("shadow_distance", 100.0)), 140.0)

static func apply(world: Node3D, options: Dictionary = {}) -> void:
	var q := Quality.preset(options)
	var v := light_values(options.get("light", DEFAULT_LIGHT))
	var sky := Sky.new()
	sky.sky_material = sky_material(v)
	sky.radiance_size = q["radiance"]
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.glow_enabled = true
	environment.glow_strength = 1.0
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_MIX
	environment.glow_normalized = true
	environment.ssao_radius = 1.6
	environment.ssao_intensity = 1.8
	environment.ssao_power = 1.4
	environment.ssao_detail = 0.6
	environment.ssao_light_affect = 0.15
	environment.ssil_radius = 4.0
	environment.ssil_intensity = 0.6
	environment.ssr_fade_in = 0.12
	environment.ssr_fade_out = 2.5
	environment.ssr_depth_tolerance = 0.3
	environment.fog_enabled = true
	environment.fog_sky_affect = 0.0
	# Volumetric fog where FogVolumes are placed (the falls' spray) and, at the light's `near_haze`, in the near air
	# (_light_environment()): the sky is left alone.
	environment.volumetric_fog_density = 0.0
	environment.volumetric_fog_length = 96.0
	environment.volumetric_fog_ambient_inject = 0.4
	environment.volumetric_fog_sky_affect = 0.0
	environment.volumetric_fog_albedo = Color("e8eef2")
	environment.volumetric_fog_anisotropy = 0.3
	environment.adjustment_enabled = true
	_light_environment(environment, v)
	var atmosphere := WorldEnvironment.new()
	atmosphere.name = "Atmosphere"
	atmosphere.environment = environment
	world.add_child(atmosphere)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	_light_sun(sun, v)
	world.add_child(sun)
	# The quality presets (with the Nordic world's own keys), then the Nordic sun's own softness.
	Quality.set_quality(world, quality_options(options))
	_quality_sun(sun, v, q)

## Quality.set_quality (the shared presets: SSAO, SSR, shadows, resolution...), then the Nordic sun's softness and reach.
static func set_quality(world: Node, options: Dictionary = {}, light: String = DEFAULT_LIGHT) -> void:
	Quality.set_quality(world, quality_options(options))
	var v := light_values(light)
	var sun := world.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		_quality_sun(sun, v, Quality.preset(options))
	_quality_sea(world, str(options.get("quality", "fast")))

## Switches a built or baked Nordic world to another light without rebuilding it.
static func set_light(world: Node, light: String = DEFAULT_LIGHT, overrides: Dictionary = {}, quality: Dictionary = {}) -> void:
	var v := light_values(light, overrides)
	var atmosphere := world.get_node_or_null("Atmosphere") as WorldEnvironment
	if atmosphere and atmosphere.environment:
		_light_environment(atmosphere.environment, v)
		# The grade (grade_lut()) only in a running world: a made ImageTexture3D is not saved with a scene, so the bake
		# (whose world is not in a tree) would keep an empty table.
		if world.is_inside_tree():
			atmosphere.environment.adjustment_color_correction = grade_lut(v.get("grade", {}))
		var sky := atmosphere.environment.sky
		if sky:
			var material := sky.sky_material as ShaderMaterial
			if material == null or material.shader == null or material.shader.resource_path != SKY_SHADER:
				sky.sky_material = sky_material(v)
			else:
				_sky_parameters(material, v)
	var sun := world.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		_light_sun(sun, v)
		_quality_sun(sun, v, Quality.preset(quality))
	_light_materials(world, v)
	_light_lamps(world, v)
	# The pavilions' outside reflections, captured again in the new light.
	if world.is_inside_tree():
		Probes.recapture(world)
		_cloud_map(world)

## The low cloud's map on the sky and the sea (in a running world only: see _cloud_parameters()).
static func _cloud_map(world: Node) -> void:
	var atmosphere := world.get_node_or_null("Atmosphere") as WorldEnvironment
	if atmosphere and atmosphere.environment and atmosphere.environment.sky:
		var sky_material := atmosphere.environment.sky.sky_material as ShaderMaterial
		if sky_material:
			sky_material.set_shader_parameter("cloud_map", Clouds.texture())
	for material in Quality.shader_materials(world):
		if material.shader.resource_path == SEA_SHADER:
			material.set_shader_parameter("cloud_map", Clouds.texture())


## The sea mirrors the same sky; the rock is as wet as the light says; the falls are lit by it.
static func _light_materials(world: Node, v: Dictionary) -> void:
	var by_shader: Dictionary = v["shaders"]
	# The forest's needles are drawn by MultiMeshes the world's material list doesn't reach.
	Forest.tune(by_shader.get(Forest.NEEDLES_SHADER, {}))
	var toward := sun_toward(v)
	# The crowns' lit side toward the sun's side of the sky.
	Forest.tune({"crown_key": toward})
	var turn := panorama_turn(v)
	var path := panorama_path(v["panorama"])
	var panorama: Texture2D = load(path) if ResourceLoader.exists(path) else null
	for material in Quality.shader_materials(world):
		var shader_path := material.shader.resource_path
		for key in by_shader.get(shader_path, {}):
			material.set_shader_parameter(key, by_shader[shader_path][key])
		if shader_path == SEA_SHADER:
			material.set_shader_parameter("sun_direction", toward)
			material.set_shader_parameter("sun_color", v["sun_color"])
			material.set_shader_parameter("panorama", panorama)
			material.set_shader_parameter("panorama_amount", 1.0 if panorama else 0.0)
			material.set_shader_parameter("panorama_turn", turn)
			material.set_shader_parameter("sky_tint", v["sky_tint"])
			material.set_shader_parameter("sky_energy", v["sky_energy"])
			material.set_shader_parameter("panorama_saturation", v["panorama_saturation"])
			for key in ["sky_contrast", "sky_mid", "zenith_shade"]:
				material.set_shader_parameter(key, v[key])
			material.set_shader_parameter("sky_fallback", v["haze_color"])
			material.set_shader_parameter("haze_color", v["haze_color"])
			material.set_shader_parameter("haze_amount", v["haze_amount"])
			_cloud_parameters(material, v)
		elif shader_path == FALLS_SHADER or shader_path == CHURN_SHADER:
			material.set_shader_parameter("light_color", (v["ambient_color"] as Color) * float(v["sky_energy"]) * 1.2)

## The furnished rooms' lights and indoor ambient in `light` (the interiors are added at runtime, after the world's
## light was set: scripts/nordic/interiors/interiors.gd calls this once they are built).
static func light_rooms(world: Node, light: String = DEFAULT_LIGHT) -> void:
	_light_rooms(world, light_values(light))

static func _light_rooms(world: Node, v: Dictionary) -> void:
	var shares: Dictionary = v.get("rooms", {})
	for node in world.find_children("*", "Node3D", true, false):
		if not node.has_meta("room"):
			continue
		if node is ReflectionProbe:
			# A room's ambient: its sky part and its lamps' bounce (Kit.reflections()), each at its share.
			var probe := node as ReflectionProbe
			# How many stops the picture's exposure rises while the eye is in this room (interiors/exposure_zone.gd).
			probe.set_meta("exposure", float(shares.get("exposure", 0.0)))
			var ambient: Color = (node.get_meta("sky", Color.BLACK) as Color) * float(shares.get("sky", 1.0)) \
				+ (node.get_meta("lamps", Color.BLACK) as Color) * float(shares.get("lamps", 1.0))
			var energy := maxf(ambient.r, maxf(ambient.g, ambient.b))
			# `dim`: a room that has darkened itself (the home office's blinds, interiors/home_wing.gd) stays dark.
			probe.ambient_color_energy = energy * float(probe.get_meta("dim", 1.0))
			if energy > 0.0:
				probe.ambient_color = Color(ambient.r / energy, ambient.g / energy, ambient.b / energy)
		elif node is Light3D:
			var share := float(shares.get(node.get_meta("room"), 1.0))
			(node as Light3D).light_energy = float(node.get_meta("authored_energy", 1.0)) * share * float(node.get_meta("dim", 1.0))
	# The furnished rooms' glazing glows with them, seen from outside (shaders/nordic_glass.gdshader).
	for material in Quality.shader_materials(world):
		if material.shader.resource_path == GLASS_SHADER:
			material.set_shader_parameter("glow", float(shares.get("glass", 0.0)))
			# The panes are made with the rooms, after the light was first set: their light's uniforms too.
			for key in v["shaders"].get(GLASS_SHADER, {}):
				material.set_shader_parameter(key, v["shaders"][GLASS_SHADER][key])

## Lamps (`LampLight` / `LanternLight`, Quality.is_lamp) shine at the light's `lamps` share of their own energy, and the
## buildings' warm windows (`Window` meshes' emission) at its `windows` share; the furnished rooms at its `rooms`.
static func _light_lamps(world: Node, v: Dictionary) -> void:
	_light_rooms(world, v)
	var share: float = v["lamps"]
	for node in world.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light.has_meta("room"):
			continue
		# The buildings' warm lights inside (buildings.gd, at W2's Lamp_ markers) go with the windows.
		var inside := String(light.name).begins_with("InteriorLight")
		if not inside and not Quality.is_lamp(light):
			continue
		if not light.has_meta("authored_energy"):
			light.set_meta("authored_energy", light.light_energy)
		light.light_energy = float(light.get_meta("authored_energy")) * (float(v["windows"]) if inside else share)
		if not inside and light is OmniLight3D:
			var lamp := light as OmniLight3D
			if not lamp.has_meta("authored_range"):
				lamp.set_meta("authored_range", lamp.omni_range)
			lamp.omni_range = float(lamp.get_meta("authored_range")) * float(v.get("lamp_reach", 1.0))
	for node in world.find_children("*", "GeometryInstance3D", true, false):
		var glow := node as GeometryInstance3D
		if not glow.has_meta("glow"):
			continue
		var material := glow.material_override as StandardMaterial3D
		if material:
			material.emission_energy_multiplier = float(glow.get_meta("glow")) * float(v["lamps" if glow.get_meta("kind", "") == "lamp" else "windows"])

# ---- The weather layer -----------------------------------------------------------------------------------------------

## The weather (scripts/nordic/weather.gd; docs/research/case_studies_life.md actions 6 and 7) is not a third light but
## a layer over whichever light is chosen, overcast or dusk: at full gloom (`cloud` 1, a heavy rain's sky) the light's
## own values are taken this far. Everything here is a property set on what the light already made (no material is
## made, no radiance redrawn, no probe recaptured), so the layer costs nothing in calm weather (it is not called) and
## a few property sets while the weather changes. The shaders take the rest from the global `nordic_weather`
## (shaders/nordic_weather.gdshaderinc): the wetness and the pools, the rings on the water, the gusts, the sky's flat
## grey ceiling and the drops on the glass.
const WEATHER := {
	# The sky and its light on everything (the ambient and the reflections come from the radiance, scaled by the
	# Environment's background energy, so the radiance itself is never redrawn), and the picture's exposure.
	"sky": 0.66,
	"exposure": 0.9,
	# What is left of the sun's light and of its sheen on the wet decks.
	"sun": 0.2,
	# The air: the depth fog begins nearer and is whole sooner, a little denser, greyer and dimmer (the far ranges and
	# the fjord's end go first); the near haze (the volumetric fog in the first hundred metres) thickens with the
	# cloud and more with the rain itself, so the far shore of the channel softens in a shower; a little more mist
	# pooled on the water.
	"fog_begin": 0.35,
	"fog_end": 0.5,
	"fog_density": 0.12,
	"fog_energy": 0.8,
	"fog_grey": 0.5,
	"near_haze": 1.5,
	"rain_haze": 2.5,
	"fog_height_density": 0.015,
	"saturation": 0.86,
	# The rooms: less daylight in through the glass (the area lights) and in a room's ambient, so the lamps carry it.
	"rooms_sky": 0.55,
	"rooms_window": 0.45,
	# The pavilions' outside reflections, captured once in the calm light, dimmed with the sky.
	"probes": 0.7,
	# What carries its own light: the far ranges' cloud bands and the mist banks (their colour).
	"far_cloud": 0.7,
	"mist": 0.8,
	"mist_density": 0.12,
}

## Lays the weather `w` ({"cloud", "rain"}: 0..1) over `light` on the world `world` (its Environment node, as
## set_light takes it). `cache` holds what it touches, found once (pass the same Dictionary each time; empty it when the
## world's rooms or probes may have changed). With `w` all zero it writes the light's own values back exactly.
static func apply_weather(world: Node, light: String, w: Dictionary, cache: Dictionary) -> void:
	if cache.is_empty():
		_weather_cache(world, cache)
	var v := light_values(light)
	var c := clampf(float(w.get("cloud", 0.0)), 0.0, 1.0)
	var r := clampf(float(w.get("rain", 0.0)), 0.0, 1.0)
	var environment := cache.get("environment") as Environment
	if environment:
		environment.background_energy_multiplier = lerpf(1.0, WEATHER["sky"], c)
		environment.tonemap_exposure = float(v["exposure"]) * lerpf(1.0, WEATHER["exposure"], c)
		environment.fog_depth_begin = float(v["fog_begin"]) * lerpf(1.0, WEATHER["fog_begin"], c)
		environment.fog_depth_end = float(v["fog_end"]) * lerpf(1.0, WEATHER["fog_end"], c)
		environment.fog_density = minf(float(v["fog_density"]) + WEATHER["fog_density"] * c, 1.0)
		var fog: Color = v["fog_color"]
		var grey := fog.get_luminance()
		environment.fog_light_color = fog.lerp(Color(grey, grey, grey), WEATHER["fog_grey"] * c)
		environment.fog_light_energy = float(v["fog_energy"]) * lerpf(1.0, WEATHER["fog_energy"], c)
		environment.fog_height_density = float(v["fog_height_density"]) + WEATHER["fog_height_density"] * c
		# The near haze: scripts/nordic/budget.gd fades it with the eye's height every frame, from this.
		environment.set_meta("near_haze", float(v.get("near_haze", 0.0)) * (1.0 + WEATHER["near_haze"] * c + WEATHER["rain_haze"] * r))
		environment.adjustment_saturation = float(v["saturation"]) * lerpf(1.0, WEATHER["saturation"], c)
	var sun := cache.get("sun") as DirectionalLight3D
	if sun:
		sun.light_energy = float(v["sun_energy"]) * lerpf(1.0, WEATHER["sun"], c)
		sun.light_specular = float(v.get("sun_specular", 1.0)) * lerpf(1.0, WEATHER["sun"], c)
	for probe: ReflectionProbe in cache["outside"]:
		if is_instance_valid(probe):
			probe.intensity = lerpf(1.0, WEATHER["probes"], c)
	var shares: Dictionary = v.get("rooms", {})
	for probe: ReflectionProbe in cache["rooms"]:
		if not is_instance_valid(probe):
			continue
		var ambient: Color = (probe.get_meta("sky", Color.BLACK) as Color) * float(shares.get("sky", 1.0)) * lerpf(1.0, WEATHER["rooms_sky"], c) \
			+ (probe.get_meta("lamps", Color.BLACK) as Color) * float(shares.get("lamps", 1.0))
		var energy := maxf(ambient.r, maxf(ambient.g, ambient.b))
		probe.ambient_color_energy = energy * float(probe.get_meta("dim", 1.0))
		if energy > 0.0:
			probe.ambient_color = Color(ambient.r / energy, ambient.g / energy, ambient.b / energy)
	for window: Light3D in cache["windows"]:
		if is_instance_valid(window):
			window.light_energy = float(window.get_meta("authored_energy", 1.0)) * float(shares.get("window", 1.0)) * lerpf(1.0, WEATHER["rooms_window"], c) \
				* float(window.get_meta("dim", 1.0))
	var by_shader: Dictionary = v["shaders"]
	var far: Dictionary = by_shader.get("res://shaders/nordic_far.gdshader", {})
	for material: ShaderMaterial in cache["far"]:
		material.set_shader_parameter("cloud_energy", float(far.get("cloud_energy", 0.8)) * lerpf(1.0, WEATHER["far_cloud"], c))
	var mist: Dictionary = by_shader.get("res://shaders/nordic_mist.gdshader", {})
	var dim := lerpf(1.0, WEATHER["mist"], c)
	for material: ShaderMaterial in cache["mist"]:
		material.set_shader_parameter("mist_color", (mist.get("mist_color", Color(0.62, 0.66, 0.7)) as Color) * dim)
		material.set_shader_parameter("mist_shade", (mist.get("mist_shade", Color(0.48, 0.52, 0.57)) as Color) * dim)
		material.set_shader_parameter("density", minf(float(mist.get("density", 0.7)) + WEATHER["mist_density"] * c, 1.0))

static func _weather_cache(world: Node, cache: Dictionary) -> void:
	var atmosphere := world.get_node_or_null("Atmosphere") as WorldEnvironment
	cache["environment"] = atmosphere.environment if atmosphere else null
	cache["sun"] = world.get_node_or_null("Sun")
	var outside: Array[ReflectionProbe] = []
	var rooms: Array[ReflectionProbe] = []
	for node in world.find_children("*", "ReflectionProbe", true, false):
		if node.has_meta("room"):
			rooms.append(node)
		elif node.name == Probes.NAME:
			outside.append(node)
	cache["outside"] = outside
	cache["rooms"] = rooms
	var windows: Array[Light3D] = []
	for node in world.find_children("*", "Light3D", true, false):
		if str(node.get_meta("room", "")) == "window":
			windows.append(node)
	cache["windows"] = windows
	var far: Array[ShaderMaterial] = []
	var mist: Array[ShaderMaterial] = []
	for material in Quality.shader_materials(world):
		match material.shader.resource_path:
			"res://shaders/nordic_far.gdshader":
				far.append(material)
			"res://shaders/nordic_mist.gdshader":
				mist.append(material)
	cache["far"] = far
	cache["mist"] = mist
