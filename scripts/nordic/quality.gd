extends RefCounted
## The graphics qualities the world can be drawn at, and what each switches on. The light (sky, sun, fog, the grade)
## is scripts/nordic/light.gd's; it lays its own keys over these presets (light.gd's QUALITY_KEYS) and calls these
## entry points, all safe to call with one argument:
##   Quality.tune_rendering(viewport, options := {}) sets what an Environment cannot hold (anti-aliasing, 3D render
##                                                    scale, SSAO/SSR/shadow quality); call it once when the game starts
##   Quality.set_quality(world, options := {})      switches a built or baked world (and its viewport) to another quality
##   Quality.default_quality()                      the quality this machine runs: AGORA_QUALITY, else "ultra" on a
##                                                    capable desktop graphics card (ultra_adapter()), else "fast"
## `options["quality"]` is one of QUALITIES: "fast" (smaller machines, and what a bake saves), "high" (video capture and
## stills) or "ultra" (a desktop graphics card: full resolution with global illumination). Any key of a preset can be
## overridden by passing it directly, e.g. Quality.set_quality(world, {"quality": "fast", "ssr": true}).

## What each quality level switches on. Costs measured on an Apple M2 at about 3000x1800 pixels: MSAA 2x ~40% of a frame,
## SSAO at medium ~25%, glow with its wide levels ~15%, SSR ~10%, soft (PCSS) sun shadows ~12%; MetalFX at 0.6-0.7
## scale removes about half of what is left. "fast" leaves SSAO off (still ~15% at its cheapest setting): pass
## {"ssao": true} to bring it back.
##
## "ultra" is for a desktop graphics card, and is what Quality.default_quality() picks on one. What its parts cost on
## the RX 9070 XT at 2560 by 1440 (measured 6 Oct), each switched off alone: SDFGI ~1.0 ms, FSR 2 ~0.8 (Godot's TAA is
## 0.3 ms cheaper but visibly softer), SSR ~0.5, soft sun ~0.4, SSAO ~0.2, volumetric fog ~0.1. Tried and left out
## because the renders showed no difference: SSIL on top of SDFGI (~0.35), full-size SSR and SSAO (~0.4, ~0.3), an 8192
## shadow atlas (~0.4) and the high soft-shadow filter (~0.4) under soft sun, blending the shadow splits (~0.45), 32
## SDFGI rays instead of 16 (~0.25).
##
## Keys: the screen-space passes (`ssao`, `ssil`, `ssr`) and their quality (`*_quality`, `*_half`: half resolution,
## `ssr_steps`); `sdfgi`, signed-distance-field global illumination (light bounced off sunlit walls into the shade),
## with its `sdfgi_*` settings; the sun's shadows (`soft_sun`: penumbrae that widen with distance, `shadow_*`);
## `volumetric` fog and its `fog_grid`; the sky's reflections (`radiance`); `glow_levels`; and the viewport's: `msaa`,
## `fxaa`, `smaa` (optional, over `fxaa`: SMAA 1x), `taa`, `render_scale` with its `upscaler` ("spatial": FSR 1 or
## MetalFX spatial, only below scale 1; "temporal": FSR 2 or MetalFX temporal, which at scale 1 is anti-aliasing alone;
## above 1, with "spatial", the picture is drawn larger and filtered down: supersampling, which tools/grain.py's
## converged reference uses), `anisotropy` and `debanding`. Optional keys, each left at Godot's own when absent:
## `sharpness` (the viewport's `fsr_sharpness`: 0 sharpens FSR 2's picture most, 2 not at all; Godot's 0.2 when
## absent), `positional_filter` and `positional_atlas` (the lamps' and rooms' shadow filter and shadow atlas),
## `roughness_limiter` and `roughness_limit` (the screen-space roughness limiter's amount and limit: specular
## anti-aliasing), `ssao_detail` and `mesh_lod`.
## With SDFGI on, Godot lights the shade from the cascades alone: a light's ambient values are not used. `sdfgi_energy`
## and `sdfgi_bounce` (light carried over more than one bounce; above 0.5 Godot warns it can run away with bright
## materials) set how bright that shade is.
const PRESETS := {
	"fast": {
		"ssao": false, "ssr": false, "ssil": false, "sdfgi": false, "volumetric": true,
		"soft_sun": false, "shadow_splits": 4, "shadow_distance": 100.0, "shadow_blend": false, "radiance": Sky.RADIANCE_SIZE_256,
		"glow_levels": [0.0, 0.0, 1.0, 0.8, 0.0, 0.0, 0.0],
		"msaa": Viewport.MSAA_DISABLED, "fxaa": true, "taa": false, "render_scale": 0.6, "upscaler": "spatial",
		"anisotropy": Viewport.ANISOTROPY_4X, "debanding": false,
		"ssao_quality": RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, "ssao_half": true,
		"ssil_quality": RenderingServer.ENV_SSIL_QUALITY_MEDIUM, "ssil_half": true, "ssr_steps": 14, "ssr_half": true,
		"shadow_atlas": 2048, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW, "fog_grid": 48,
	},
	"high": {
		"ssao": true, "ssr": true, "ssil": false, "sdfgi": false, "volumetric": true,
		"soft_sun": true, "shadow_splits": 4, "shadow_distance": 110.0, "shadow_blend": false, "radiance": Sky.RADIANCE_SIZE_512,
		"glow_levels": [0.0, 0.0, 1.0, 0.0, 1.0, 0.4, 0.0],
		"msaa": Viewport.MSAA_2X, "fxaa": false, "taa": false, "render_scale": 1.0, "upscaler": "spatial",
		"anisotropy": Viewport.ANISOTROPY_4X, "debanding": false,
		"ssao_quality": RenderingServer.ENV_SSAO_QUALITY_MEDIUM, "ssao_half": true,
		"ssil_quality": RenderingServer.ENV_SSIL_QUALITY_MEDIUM, "ssil_half": true, "ssr_steps": 24, "ssr_half": true,
		"shadow_atlas": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, "fog_grid": 64,
	},
	"ultra": {
		"ssao": true, "ssr": true, "ssil": false, "sdfgi": true, "volumetric": true,
		"soft_sun": true, "shadow_splits": 4, "shadow_distance": 200.0, "shadow_blend": false, "radiance": Sky.RADIANCE_SIZE_1024,
		"glow_levels": [0.0, 0.0, 1.0, 0.0, 1.0, 0.4, 0.0],
		"msaa": Viewport.MSAA_DISABLED, "fxaa": false, "taa": false, "render_scale": 1.0, "upscaler": "temporal",
		"anisotropy": Viewport.ANISOTROPY_16X, "debanding": true,
		"ssao_quality": RenderingServer.ENV_SSAO_QUALITY_HIGH, "ssao_half": true,
		"ssil_quality": RenderingServer.ENV_SSIL_QUALITY_MEDIUM, "ssil_half": true, "ssr_steps": 64, "ssr_half": true,
		"shadow_atlas": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, "fog_grid": 128,
		"sdfgi_cascades": 6, "sdfgi_cell": 0.2, "sdfgi_energy": 1.3, "sdfgi_bounce": 0.9, "sdfgi_rays": RenderingServer.ENV_SDFGI_RAY_COUNT_16,
	},
}
## The quality levels, cheapest first (F9 steps through them in this order).
const QUALITIES: Array[String] = ["fast", "high", "ultra"]
## Desktop graphics cards that hold "ultra" at 2560 by 1440, matched against RenderingServer.get_video_adapter_name()
## (case-insensitive regular expressions): AMD's RX 6700 and up, 7700 and up and the 9060/9070; NVIDIA's RTX 2070 and
## up and the 30, 40 and 50 series from their 60s; Intel's Arc A750/A770 and B570/B580. A laptop's or other
## mobile part ("Laptop", "Mobile", "Max-Q", or a model number ending in M, such as RX 7600M) never counts.
const ULTRA_ADAPTERS := ["radeon rx (6[7-9]\\d\\d|7[7-9]\\d\\d|90[6-9]\\d)", "rtx (20[78]|30[6-9]|40[6-9]|50[6-9])\\d",
	"arc.*(a7[57]0|b5[78]0)"]
const MOBILE_ADAPTER := "laptop|mobile|max-q|\\d{3,4}m\\b"

## The preset for `options` (its quality, "fast" when it names none, with any directly passed keys laid over it).
static func preset(options: Dictionary = {}) -> Dictionary:
	var level: String = options.get("quality", "fast")
	var result: Dictionary = PRESETS.get(level, PRESETS["fast"]).duplicate()
	for key in options:
		if key != "quality" and key != "light":
			result[key] = options[key]
	return result

## `level` if it is one of QUALITIES, otherwise this machine's default.
static func quality_name(level: String) -> String:
	return level if PRESETS.has(level) else default_quality()

## The quality this machine runs unless the user picks another: AGORA_QUALITY (fast, high or ultra) when set, else
## "ultra" on a capable desktop graphics card under Forward+ (ultra_adapter()), else "fast". Headless runs get "fast".
static func default_quality() -> String:
	var chosen := OS.get_environment("AGORA_QUALITY")
	if PRESETS.has(chosen):
		return chosen
	if RenderingServer.get_current_rendering_method() != "forward_plus" \
			or RenderingServer.get_video_adapter_type() != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		return "fast"
	return "ultra" if ultra_adapter(RenderingServer.get_video_adapter_name()) else "fast"

## Whether a graphics card of this name (RenderingServer.get_video_adapter_name()) is a desktop one that runs "ultra":
## one of ULTRA_ADAPTERS, and not a laptop's.
static func ultra_adapter(adapter: String) -> bool:
	var name := adapter.to_lower()
	if RegEx.create_from_string(MOBILE_ADAPTER).search(name):
		return false
	for pattern: String in ULTRA_ADAPTERS:
		if RegEx.create_from_string(pattern).search(name):
			return true
	return false

## The parts of the Environment that a quality level changes.
static func _quality_environment(environment: Environment, q: Dictionary) -> void:
	var levels: Array = q["glow_levels"]
	for index in levels.size():
		environment.set_glow_level(index, levels[index])
	environment.ssao_enabled = q["ssao"]
	environment.ssil_enabled = q["ssil"]
	environment.ssr_enabled = q["ssr"]
	environment.ssr_max_steps = q["ssr_steps"]
	if q.has("ssao_detail"):
		environment.ssao_detail = q["ssao_detail"]
	environment.volumetric_fog_enabled = q["volumetric"]
	environment.sdfgi_enabled = q["sdfgi"]
	if q["sdfgi"]:
		# Occlusion keeps bounced light from leaking through walls; the sky's light comes in through the cascades.
		environment.sdfgi_use_occlusion = true
		environment.sdfgi_read_sky_light = true
		environment.sdfgi_cascades = q["sdfgi_cascades"]
		environment.sdfgi_min_cell_size = q["sdfgi_cell"]
		environment.sdfgi_energy = q["sdfgi_energy"]
		environment.sdfgi_bounce_feedback = q["sdfgi_bounce"]
	if environment.sky:
		environment.sky.radiance_size = q["radiance"]

## The parts of the sun that a quality level changes (the Nordic light then sets its own softness and reach). Soft sun
## shadows (penumbrae that widen with distance) cost about a quarter of a fast frame.
static func _quality_sun(sun: DirectionalLight3D, q: Dictionary) -> void:
	sun.light_angular_distance = 0.5 if q["soft_sun"] else 0.0
	sun.shadow_blur = 1.2 if q["soft_sun"] else 1.8
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q["shadow_splits"] >= 4 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = q["shadow_distance"]
	sun.directional_shadow_blend_splits = q["shadow_blend"]

## Switches a built (or baked) world to another quality level without rebuilding it, e.g. for video capture:
##   Quality.set_quality(world, {"quality": "high"})
## It also calls tune_rendering for the world's viewport when the world is in the tree.
static func set_quality(world: Node, options: Dictionary = {}) -> void:
	var q := preset(options)
	var atmosphere := world.get_node_or_null("Atmosphere") as WorldEnvironment
	if atmosphere:
		_quality_environment(atmosphere.environment, q)
	var sun := world.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		_quality_sun(sun, q)
	# The larger bushes cast shadows only under a soft sun (scripts/nordic/forest.gd BUSH_SHADOWS).
	world.set_meta("soft_shadows", bool(q["soft_sun"]))
	var bushes := world.get_node_or_null("Flora/Forest/BushShadows") as Node3D
	if bushes:
		bushes.visible = bool(q["soft_sun"])
	if world.is_inside_tree():
		tune_rendering(world.get_viewport(), options)

## Every ShaderMaterial a built or baked world draws with, once each (overrides and the meshes' own surfaces).
static func shader_materials(world: Node) -> Array[ShaderMaterial]:
	var seen := {}
	for node in world.find_children("*", "GeometryInstance3D", true, false):
		var instance := node as GeometryInstance3D
		var materials: Array = [instance.material_override]
		var mesh_instance := instance as MeshInstance3D
		if mesh_instance and mesh_instance.mesh:
			for surface in mesh_instance.mesh.get_surface_count():
				materials.append(mesh_instance.get_surface_override_material(surface))
				materials.append(mesh_instance.mesh.surface_get_material(surface))
		for material in materials:
			if material is ShaderMaterial and (material as ShaderMaterial).shader:
				seen[material] = true
	var result: Array[ShaderMaterial] = []
	result.assign(seen.keys())
	return result

## A lamp is a lantern's or lamp post's light: an unshadowed OmniLight3D or SpotLight3D named `LanternLight` or
## `LampLight`. Name a new lamp's light so (the light's own name: a group's name is changed by Godot when a sibling
## already has it). Fills, fires, the rooms' own lights and anything that casts shadows are not lamps.
static func is_lamp(light: Light3D) -> bool:
	if light.shadow_enabled or not (light is OmniLight3D or light is SpotLight3D):
		return false
	var label := String(light.name)
	return label.begins_with("LanternLight") or label.begins_with("LampLight")

## What an Environment cannot hold: anti-aliasing, the 3D render scale and the quality of the screen-space
## passes and shadow maps. These are per window or global, so they are not in the saved scene: call this once
## when the game starts. "fast" turns off MSAA (about 40% of the frame at Retina size), uses FXAA and renders 3D at
## 60% through MetalFX (FSR elsewhere); "high" keeps MSAA 2x at full resolution; "ultra" renders at full resolution
## through FSR 2 (MetalFX temporal on a Mac), whose temporal anti-aliasing also settles the noise of SSIL, SSR and the
## global illumination.
static func tune_rendering(viewport: Viewport, options: Dictionary = {}) -> void:
	var q := preset(options)
	viewport.msaa_3d = q["msaa"]
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if q.get("smaa", false) \
		else Viewport.SCREEN_SPACE_AA_FXAA if q["fxaa"] else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = q["taa"]
	viewport.anisotropic_filtering_level = q["anisotropy"]
	viewport.use_debanding = q["debanding"]
	# How coarse a mesh's level of detail may get, in pixels of error (Godot's default 1; a world may ask for finer).
	viewport.mesh_lod_threshold = float(q.get("mesh_lod", 1.0))
	var scale: float = q["render_scale"]
	var metal := RenderingServer.get_current_rendering_driver_name() == "metal"
	if q["upscaler"] == "temporal":
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL if metal else Viewport.SCALING_3D_MODE_FSR2
		viewport.scaling_3d_scale = scale
	elif scale < 0.999:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL if metal else Viewport.SCALING_3D_MODE_FSR
		viewport.scaling_3d_scale = scale
	else:
		# Above 1 the picture is drawn larger and filtered down to the window (supersampling).
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		viewport.scaling_3d_scale = scale if scale > 1.001 else 1.0
	viewport.fsr_sharpness = float(q.get("sharpness", 0.2))
	# Specular anti-aliasing: roughness raised where the normals vary within a pixel (Godot's defaults 0.25 and 0.18).
	RenderingServer.screen_space_roughness_limiter_set_active(true, float(q.get("roughness_limiter", 0.25)),
		float(q.get("roughness_limit", 0.18)))
	var blur_passes := 1 if q["ssao_quality"] == RenderingServer.ENV_SSAO_QUALITY_VERY_LOW else 2
	RenderingServer.environment_set_ssao_quality(q["ssao_quality"], q["ssao_half"], 0.5, blur_passes, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(q["ssil_quality"], q["ssil_half"], 0.5, 4, 50.0, 300.0)
	RenderingServer.environment_set_ssr_half_size(q["ssr_half"])
	RenderingServer.directional_shadow_atlas_set_size(q["shadow_atlas"], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(q["shadow_filter"])
	# Lamps' and rooms' shadows (Godot's project default is soft-low, 4 taps).
	var positional: int = q.get("positional_filter", RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.positional_soft_shadow_filter_set_quality(positional)
	if q.has("positional_atlas"):
		viewport.positional_shadow_atlas_size = q["positional_atlas"]
	RenderingServer.environment_set_volumetric_fog_volume_size(q["fog_grid"], q["fog_grid"])
	if q["sdfgi"]:
		RenderingServer.environment_set_sdfgi_ray_count(q["sdfgi_rays"])
