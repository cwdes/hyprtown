shader_type spatial;
// The wet band on whatever stands in the Nordic sea (scripts/nordic/waterline.gd: piles, posts, the landing's concrete,
// the jetty, the boat's hull): a sleeve a few millimetres proud of the surface, from just under the water to wet_top
// over it. Darkest and glossiest at the waterline, where the swell washes it (the freshly wetted strip rises and falls
// with the same swell as the sea's foam ring), drying upward to a ragged edge, so a post reads as standing in water,
// never as a white or black collar. Laid over the surface by its alpha, so concrete darkens a lot and black timber
// mostly gains a sheen.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

// The world's one swell and clock (the sea's foam rings breathe with the same one; scripts/nordic/wind.gd).
#include "res://shaders/nordic_wind.gdshaderinc"

uniform float wet_top = 0.55;
uniform vec3 wet_color : source_color = vec3(0.035, 0.038, 0.036);
// As the sea's (shaders/nordic_sea.gdshader): where the swell comes from, and how it breathes.
uniform vec2 swell_from = vec2(0.93, 0.37);
uniform float sea_level = 0.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec3 p = world_position;
	float y = p.y - sea_level;
	// Round a post the edge is ragged (a stain drying unevenly), and it runs down in streaks here and there.
	float around = p.x * 3.1 + p.z * 2.7;
	float ragged = noise(vec2(around * 2.0, 0.5)) * 0.6 + noise(vec2(around * 7.0, 3.7)) * 0.4;
	float top = wet_top * (0.45 + 0.55 * ragged);
	float damp = 1.0 - smoothstep(top * 0.55, top, y);
	// The swell washing up it: the freshly wetted strip, a hand's height, rising and falling.
	float swell = nordic_swell(p.xz, swell_from, nordic_time);
	float washed = 1.0 - smoothstep(0.0, 0.05 + 0.1 * swell, y);
	// A thin tide line of grime just over the water, a little darker still.
	float tide = (1.0 - smoothstep(0.0, 0.035, abs(y - 0.06 - 0.03 * ragged))) * 0.35;
	ALBEDO = wet_color * (1.0 - tide);
	ROUGHNESS = mix(0.5, 0.18, max(washed, damp * 0.4));
	SPECULAR = 0.5;
	ALPHA = clamp(damp * 0.55 + washed * 0.3 + tide, 0.0, 0.85);
}
