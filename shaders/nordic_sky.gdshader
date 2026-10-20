shader_type sky;
// The Nordic sky (scripts/nordic/light.gd): a photographed overcast (or dusk) sky from Poly Haven (CC0), turned so its
// bright patch sits where the light's sun is, tinted and scaled for the light, with haze over the horizon so the far
// mountains and the sea melt into it. The sea (shaders/nordic_sea.gdshader) reads the same panorama with the same
// mapping and tint for what it mirrors. Under it, torn low cloud drifts downwind (nordic_clouds.gdshaderinc; LOOK_PLAYBOOK
// action 22), the same cloud the sea mirrors and the sky display is veiled by; left out of the radiance (the ambient and
// reflections stay as they were, and a clock that moves never redraws them).
// The light the world is lit by is shaped apart from the sky you see (research/light_atmosphere.md action 7): in the
// radiance pass (AT_CUBEMAP_PASS, which every surface's ambient and reflections come from) the sky follows the CIE
// standard overcast instead of the art-directed low ceiling: brightest at the zenith (`radiance_zenith` times the
// horizon), falling to the horizon as (1 + 2 sin(elevation)) / 3 does, and below the horizon a dark ground
// (`ground_color` times `ground_energy`, times sky_energy) rather than the horizon's haze carried on down. So tops are
// lit, sides less, undersides and soffits darkest, as under a real overcast; the sky on screen is unchanged.
render_mode use_debanding;

#include "res://shaders/nordic_clouds.gdshaderinc"
// The weather's gloom (nordic_weather.z; scripts/nordic/weather.gd): in the sky you see only, the clouds' shapes
// flatten toward one grey ceiling, the haze climbs higher and the low scud thickens; its darkness is the Environment's
// background energy (scripts/nordic/light.gd apply_weather()), which scales the radiance too, so that is never redrawn.
#include "res://shaders/nordic_weather.gdshaderinc"

uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform float panorama_amount = 1.0;
// Added to the panorama's u (one turn = 1.0) so its sun lands at the light's azimuth.
uniform float panorama_turn = 0.0;
uniform vec3 sky_tint : source_color = vec3(1.0);
uniform float sky_energy = 1.0;
// How much of the panorama's own colour is kept under the tint (dusk keeps little of its sunset's browns and violets,
// so blue hour is blue).
uniform float panorama_saturation = 1.0;
// The panorama's clouds drawn out (their light and shade about `sky_mid`, raised to `sky_contrast`) and the sky darker
// overhead than at the horizon (`zenith_shade` at the zenith): an overcast's low ceiling of slate cloud with the light
// coming in under it at the horizon (02, 03, 06), rather than a flat white sheet.
uniform float sky_contrast = 1.0;
uniform float sky_mid = 1.0;
uniform float zenith_shade = 1.0;

// Without the panorama (not fetched yet): a plain overcast gradient.
uniform vec3 sky_fallback : source_color = vec3(0.62, 0.66, 0.70);
uniform vec3 zenith_fallback : source_color = vec3(0.42, 0.46, 0.52);
uniform vec3 haze_color : source_color = vec3(0.60, 0.64, 0.68);
uniform float haze_amount = 0.6;
// How far above the horizon the haze reaches (radians, roughly).
uniform float haze_height = 0.12;
// The brightest the sky may be (linear, after tint and energy): a sunset panorama's glow, mirrored in every pane of
// glass and the water, would otherwise outshine the lit windows.
uniform float sky_clamp = 1000.0;
// The low cloud: the grey it leans toward (times sky_energy), how dark its heart is against the sky behind, and how
// much of it shows (the light's: scripts/nordic/light.gd).
uniform vec3 cloud_tone : source_color = vec3(0.6, 0.64, 0.7);
uniform float cloud_shade = 0.7;
uniform float cloud_amount = 0.0;
// The radiance's shape (see the top): the zenith's brightness as a multiple of the horizon's (0 keeps the visible
// sky's shape in the radiance, zenith_shade and all), the whole radiance scaled by `radiance_energy`, and the ground
// below the horizon, reached over `ground_blend` (sine of the angle below the horizon).
uniform float radiance_zenith = 0.0;
uniform float radiance_energy = 1.0;
uniform vec3 ground_color : source_color = vec3(0.3, 0.3, 0.28);
uniform float ground_energy = 0.15;
uniform float ground_blend = 0.18;
// Blue hour's Belt of Venus (research/light_atmosphere.md action 21): opposite the set sun (`venus_toward`, level), a
// faint pink band about 7 to 20 degrees up (`venus_color`, times sky_energy, mixed in at `venus_amount`), over the
// Earth's own grey-blue shadow rising from the horizon (the sky darkened by `earth_shadow` toward `shadow_color`).
// In the sky you see only; 0 leaves it out.
uniform vec3 venus_toward = vec3(0.0, 0.0, 1.0);
uniform vec3 venus_color : source_color = vec3(0.86, 0.66, 0.72);
uniform float venus_amount = 0.0;
uniform vec3 shadow_color : source_color = vec3(0.32, 0.38, 0.52);
uniform float earth_shadow = 0.0;

void sky() {
	vec3 d = normalize(EYEDIR);
	// Below the horizon the panorama's ground would show: the sky's own haze carries on instead.
	vec3 look = vec3(d.x, max(d.y, 0.0), d.z);
	look = normalize(look + vec3(0.0, 0.0001, 0.0));
	float u = atan(look.x, -look.z) / (2.0 * PI) + 0.5 + panorama_turn;
	float v = acos(clamp(look.y, -1.0, 1.0)) / PI;
	vec3 fallback = mix(sky_fallback, zenith_fallback, smoothstep(0.0, 0.8, look.y));
	vec3 photo = texture(panorama, vec2(u, v)).rgb;
	photo = mix(vec3(dot(photo, vec3(0.2126, 0.7152, 0.0722))), photo, panorama_saturation);
	float photo_lum = max(dot(photo, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
	float gloom = AT_CUBEMAP_PASS ? 0.0 : clamp(nordic_weather.z, 0.0, 1.0);
	photo *= pow(photo_lum / sky_mid, mix(sky_contrast, 0.55, gloom) - 1.0);
	vec3 color = mix(fallback, photo, panorama_amount) * sky_tint * sky_energy;
	bool shaped = AT_CUBEMAP_PASS && radiance_zenith > 0.0;
	if (shaped) {
		// CIE overcast: L(elevation) = L_horizon (1 + (zenith / horizon - 1) sin(elevation)); 3 is the standard's.
		color *= 1.0 + (radiance_zenith - 1.0) * look.y;
	} else {
		color *= mix(1.0, zenith_shade, smoothstep(0.04, 0.8, look.y));
	}
	if (!AT_CUBEMAP_PASS && cloud_amount > 0.0) {
		color = nordic_cloud_over(color, nordic_cloud_ray(nordic_eye, d), min(cloud_amount * (1.0 + 0.6 * gloom), 1.0), cloud_tone, cloud_shade, sky_energy);
	}
	float haze = (1.0 - smoothstep(0.0, haze_height * (1.0 + 2.5 * gloom), d.y)) * mix(haze_amount, 0.85, gloom);
	color = mix(color, haze_color * sky_energy, clamp(haze, 0.0, 1.0));
	if (!AT_CUBEMAP_PASS && venus_amount > 0.0) {
		vec2 flat_dir = normalize(d.xz + vec2(0.0001));
		float across = smoothstep(-0.2, 0.9, dot(flat_dir, normalize(venus_toward.xz + vec2(0.0001))));
		float band = smoothstep(0.08, 0.2, d.y) * (1.0 - smoothstep(0.24, 0.42, d.y));
		float below = 1.0 - smoothstep(0.02, 0.13, d.y);
		color = mix(color, shadow_color * sky_energy, earth_shadow * below * across * step(0.0, d.y));
		color = mix(color, venus_color * sky_energy, venus_amount * band * across);
	}
	if (shaped) {
		color = mix(color, ground_color * ground_energy * sky_energy, smoothstep(0.0, ground_blend, -d.y));
		color *= radiance_energy;
	}
	COLOR = min(color, vec3(sky_clamp));
}
