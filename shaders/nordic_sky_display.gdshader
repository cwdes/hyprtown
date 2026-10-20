// The sky display's light (scripts/nordic/sky_display.gd): pale blue projected light, a little see-through, bright
// enough to bloom in the Environment's glow. Unlit and exempt from fog (the distance fog and the volumetric fog
// would otherwise wash it out at 600 m), drawn after the mist and the rest of the transparent world (render priority),
// still hidden by anything solid in front of it. Its brightness and tint follow the light (scripts/nordic/light.gd's
// LIGHTS: `energy`, `tint`, `opacity`), dimmer at dusk so it doesn't blow out, stronger against the bright overcast.
//
// Crisp at every quality, Fast's 60% render scale and FXAA included: nothing is left to the anti-aliasing. The type is
// drawn from a multichannel signed distance field of its glyphs (`mode` 0: the font's MSDF atlas, as Godot's own
// MSDF text is drawn), its edge resolved to the pixel wherever it lands; the lines (`mode` 1) carry their distance
// across them and are resolved the same way, never thinner than a pixel and a half (fainter instead); the halos
// (`mode` 2) are soft cards behind each part.
//
// Clouds now and then (DECISIONS 87): torn low cloud drifts across the display in the day, partly veiling it: its light
// thinner, milkier and its glow scattered where cloud passes, never hidden. The cloud is the sky's own
// (nordic_clouds.gdshaderinc, scripts/nordic/clouds.gd): at each point of the display, the cloud the eye's ray through
// that point meets at the cloud deck, which lies at the display's height, so what crosses the display is what is seen
// drifting in the sky round it and in the sea; drawn there, behind the display, while the display's light is thinned
// where it passes, it reads as a projection sitting in passing cloud. `veil_strength` is the light's own (none at dusk).
// (The mist card in front of the display that DECISIONS 87 drew veiled the far mountains under it as a pale rectangle
// once there was cloud all round: gone.)
//
// Light in the cloud (docs/research/case_studies_life.md, action 18): where the sky's low cloud drifts round and behind
// the display, it catches the display's light (`mode` 3, a wide soft card behind it): a faint glow of its own colour
// in the passing cloud, strongest near the display and only where there is cloud, so the display reads as light shining
// in the weather rather than a sign pasted on the sky. The display's own brightness is untouched (the owner's choice);
// the catch is light added to the cloud. At dusk, when the cloud no longer veils it, it is a little stronger, like a
// lighthouse beam in the murk (`catch_strength`, set by scripts/nordic/sky_display.gd from the world's light).
//
// In the weather (DECISIONS 127): at 600 m there is air between, so its light is softened a little toward the mist's
// colour (`haze`, by light, set by scripts/nordic/sky_display.gd), more as the weather's gloom gathers and the rain
// falls (nordic_weather.z, .x), and its glow scattered wider then; the cloud's catch behind it grows in the gloom too,
// where the filled air takes its light even between the scud. Softened, never washed out: at full rain it keeps about
// four fifths of its light.
//
// A value the display keeps as last known while the Agora server is away is greyed (`grey`, per part): its colour
// drawn to a neutral grey, so stale reads as stale at a glance.
//
// The hologram's life is slow and small: faint scanlines that drift upward (faded out wherever they would be finer than
// three pixels, so they never shimmer into moire) and a soft sheen that crosses it every few seconds. Nothing flickers.
shader_type spatial;
render_mode unshaded, fog_disabled, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/nordic_clouds.gdshaderinc"
#include "res://shaders/nordic_weather.gdshaderinc"

uniform int mode = 0;
uniform vec3 tint : source_color = vec3(0.62, 0.86, 1.0);
uniform float energy = 2.0;
uniform float opacity = 0.88;
// The type's glyph atlas (MSDF, linear data) and its distance range in atlas pixels.
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform float px_range = 16.0;
// The type's own glow: how strong, out to the edge of the distance field.
uniform float type_glow = 0.22;
// A line's width in metres (UV.y is the distance across it).
uniform float stroke = 1.0;
// A halo's strength at its middle.
uniform float halo = 0.16;
// Scanlines: spacing in metres, depth (share of the light they take away), drift in lines per second.
uniform float scan_spacing = 2.0;
uniform float scan_depth = 0.22;
uniform float scan_drift = 0.25;
// The sheen: how much brighter, how wide (metres), how many seconds between passes, and the display's width.
uniform float sheen = 0.18;
uniform float sheen_width = 36.0;
uniform float sheen_period = 9.0;
uniform float span = 300.0;
// The clouds: how much the light allows (0 none), the mist's colour, the most a cloud's heart veils (0.7 is milky, still
// readable).
uniform float veil_strength = 1.0;
uniform vec3 veil_color : source_color = vec3(0.87, 0.89, 0.92);
uniform float veil_peak = 0.7;
// The cloud's thin edges leave it clear: it veils from this much cloud up.
uniform float veil_from = 0.6;
// How much of its light the passing cloud round it catches (`mode` 3): 0 none.
uniform float catch_strength = 0.16;
// The air between in calm weather: the share its light is softened toward the mist's colour.
uniform float haze = 0.08;
// The display's own horizontal (world), set by the script.
uniform vec3 across = vec3(0.0, 0.0, 1.0);
// Each part's share: 1 for what is live, less for a dim icon or a caption.
instance uniform float level = 1.0;
// 1 for a value kept as last known while the server is away: greyed.
instance uniform float grey = 0.0;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float median(float r, float g, float b) {
	return max(min(r, g), min(max(r, g), b));
}

// The hologram's light at this point: scanlines and the passing sheen.
float life() {
	float line = world.y / scan_spacing - TIME * scan_drift;
	float fine = smoothstep(0.22, 0.34, fwidth(line));
	float scan = 1.0 - scan_depth * (1.0 - fine) * (0.5 + 0.5 * sin(6.2831853 * line));
	float x = dot(world, across);
	float pass = mod(TIME, sheen_period) / sheen_period * (span + 4.0 * sheen_width) - 0.5 * span - 2.0 * sheen_width;
	return scan + sheen * exp(-pow((x - pass) / sheen_width, 2.0));
}

// How veiled the display is at this point: 0 clear, up to veil_peak in a cloud's heart: the sky's low cloud along the
// eye's ray through it (scripts/nordic/sky_display.gd veil_at() is the same from a fixed eye).
float veil() {
	if (veil_strength <= 0.0) {
		return 0.0;
	}
	return smoothstep(veil_from, 1.0, nordic_cloud_ray(nordic_eye, normalize(world - nordic_eye)).x) * veil_peak * veil_strength;
}

// The air between: calm haze, more in the gloom and the rain.
float air() {
	return clamp(haze + 0.2 * clamp(nordic_weather.z, 0.0, 1.0) + 0.08 * clamp(nordic_weather.x, 0.0, 1.0), 0.0, 0.4);
}

void fragment() {
	vec3 ink = mix(tint, vec3(dot(tint, vec3(0.3, 0.5, 0.2))) * 0.8, grey);
	float h = air();
	vec3 light = mix(ink * energy, veil_color * energy * 0.5, h);
	float shown = opacity * min(level * 1.4, 1.0) * (1.0 - 0.5 * h);
	float v = veil();
	if (mode == 3) {
		// The cloud along the eye's ray through this point, lit by the display: a soft ellipse round it, only in cloud,
		// and in the gloom a fainter glow in the filled air between the scud.
		float cloud = smoothstep(0.2, 0.85, nordic_cloud_ray(nordic_eye, normalize(world - nordic_eye)).x);
		float gloom = clamp(nordic_weather.z, 0.0, 1.0);
		vec2 q = (UV - 0.5) * 2.0;
		float near = exp(-dot(q * vec2(1.0, 1.4), q * vec2(1.0, 1.4)) * 3.0);
		ALBEDO = mix(tint, veil_color, 0.3) * energy * 0.5;
		ALPHA = clamp(opacity * catch_strength * (cloud * (1.0 + 0.6 * gloom) + 0.35 * gloom) * near, 0.0, 1.0);
	} else if (mode == 2) {
		// Veiled: the light thinner and milkier, the glow scattered wider and softer (the halos too).
		light = mix(light, veil_color * energy * 0.5, 0.35 * v);
		// The soft bleed of light round a part: a card behind it, brightest in its middle, gone well before its edges.
		float r = length((UV - 0.5) * 2.0);
		float falloff = exp(-r * r * 3.5) * (1.0 - smoothstep(0.6, 1.0, r));
		ALBEDO = light * 0.6;
		ALPHA = clamp(opacity * level * halo * falloff * (1.0 + 1.4 * v + 1.5 * h), 0.0, 1.0);
	} else if (mode == 1) {
		shown *= 1.0 - 0.8 * v;
		light = mix(light, veil_color * energy * 0.5, 0.35 * v);
		float d = abs(UV.y);
		float w = max(fwidth(UV.y), 1e-5);
		float half_width = max(stroke * 0.5, w * 0.75);
		float cover = clamp((half_width - d) / w + 0.5, 0.0, 1.0) * min(stroke * 0.5 / half_width, 1.0);
		ALBEDO = light * level * life();
		ALPHA = clamp(shown * cover * COLOR.a, 0.0, 1.0);
	} else {
		shown *= 1.0 - 0.8 * v;
		light = mix(light, veil_color * energy * 0.5, 0.35 * v);
		vec4 s = texture(atlas, UV);
		float d = median(s.r, s.g, s.b) - 0.5;
		vec2 per_pixel = vec2(1.0) / max(fwidth(UV), vec2(1e-6));
		float px_size = max(0.5 * dot(vec2(px_range) / vec2(textureSize(atlas, 0)), per_pixel), 1.0);
		float cover = clamp(d * px_size + 0.5, 0.0, 1.0);
		float glow = type_glow * (1.0 + 2.0 * v + 2.0 * h) * pow(smoothstep(-0.5, 0.0, d), 3.0 - 1.5 * v) * (1.0 - cover);
		ALBEDO = light * level * life();
		ALPHA = clamp(shown * (cover + glow), 0.0, 1.0);
	}
}
