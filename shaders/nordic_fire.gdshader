shader_type spatial;
// Flames (scripts/nordic/interiors/lodge.gd's hearth, home_wing.gd's linear fire; docs/research/case_studies_life.md
// action 5): drawn additively so they need no sorting. Ambient motion, like water: it stands for nothing.
//   - a tongue (curtain 0): one flame on a 0..1 quad (v = 0 at the top), rising through scrolling noise, licking up and
//     dying back on its own beat (`seed`), so a few crossed quads over the logs never move as one;
//   - a curtain (curtain 1): a gas fire's flames along a burner `span` metres long on one quad `height` metres tall: a
//     ragged top that rises and falls along it, tongues that part, merge and lick up, a blue line at the burner, so it
//     never reads as an even row of teeth.
// Both breathe with fire_flicker() on the world's clock (`nordic_time`), which the fire's light follows on the CPU
// (scripts/nordic/interiors/fire.gd flicker(), the same sum), so the room brightens as the flames rise.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://shaders/nordic_wind.gdshaderinc"

uniform float seed = 0.0;
uniform float strength = 1.6;
uniform float curtain = 0.0;
uniform float span = 1.0;
uniform float height = 0.3;

// The fire's breath: 1 on average, about ±0.25 at most (fire.gd flicker()).
float fire_flicker(float t, float s) {
	return 1.0 + 0.10 * sin(t * 7.1 + s) + 0.07 * sin(t * 12.7 + 1.3 + s * 2.0) + 0.06 * sin(t * 3.3 + s * 0.7)
		+ 0.04 * sin(t * 19.3 + s * 3.1);
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int k = 0; k < 4; k++) {
		total += noise(p) * amplitude;
		p *= 2.1;
		amplitude *= 0.5;
	}
	return total;
}

vec3 flame_colour(float heat) {
	vec3 cool = vec3(0.95, 0.30, 0.05);
	vec3 warm = vec3(1.0, 0.62, 0.20);
	vec3 hot = vec3(1.0, 0.88, 0.58);
	return mix(mix(cool, warm, smoothstep(0.1, 0.5, heat)), hot, smoothstep(0.55, 0.95, heat));
}

void fragment() {
	float y = 1.0 - UV.y;
	float clock = mod(nordic_time, 3600.0);
	float breath = fire_flicker(clock, 0.0);
	if (curtain < 0.5) {
		// A tongue: its own licks (rising and dying back every second or two), on the fire's breath.
		float t = clock * 1.7 + seed * 7.3;
		float lick = 0.72 + 0.2 * sin(clock * 2.3 + seed * 5.1) * sin(clock * 1.37 + seed * 2.3) + 0.25 * (noise(vec2(clock * 2.6, seed * 3.7)) - 0.5);
		float reach = clamp(lick * breath, 0.35, 1.15);
		float n = fbm(vec2(UV.x * 3.2 + seed, y * 2.6 - t));
		float sway = (fbm(vec2(y * 1.5 - t * 0.6, seed)) - 0.5) * 0.34 * y;
		float half_width = mix(0.36, 0.04, pow(clamp(y / reach, 0.0, 1.0), 0.8));
		float d = abs(UV.x - 0.5 - sway);
		float body = 1.0 - smoothstep(half_width * 0.35, half_width, d + (n - 0.5) * 0.12);
		float top = 1.0 - smoothstep(0.35 * reach, 0.95 * reach, y + (n - 0.5) * 0.55);
		// A torn tip now and then: a wisp breaking off the top and fading as it rises.
		float tip = smoothstep(0.62, 0.8, fbm(vec2(UV.x * 5.0 + seed, y * 4.0 - t * 1.6))) * smoothstep(0.5 * reach, 0.8 * reach, y) * (1.0 - smoothstep(0.8, 1.0, y));
		float base = smoothstep(0.0, 0.08, y);
		float shape = clamp(max(body * top, tip * 0.6) * base, 0.0, 1.0);
		ALBEDO = flame_colour(shape * (1.0 - y * 0.6)) * shape * strength;
	} else {
		// A curtain along the burner: metres along it, and up it.
		float x = UV.x * span;
		float up = y * height;
		float t = clock + seed * 11.0;
		// The ragged top: tall stretches and low ones drifting along the burner, rising and falling on the breath.
		float ridge = fbm(vec2(x * 2.4 + seed, t * 0.45));
		float flutter = noise(vec2(x * 9.0 - t * 0.7, t * 2.1 + seed));
		float top = height * clamp((0.28 + 0.62 * ridge + 0.22 * (flutter - 0.5)) * breath, 0.12, 1.0);
		// Tongues that part and merge: a lick pattern along the burner whose spacing wanders, rising up the flame.
		float part = fbm(vec2(x * 5.0, up * 3.0 - t * 1.9 + seed));
		float tongues = smoothstep(0.25, 0.75, 0.5 + 0.5 * sin(x * 31.0 + part * 7.0 - t * 0.8));
		float rising = fbm(vec2(x * 11.0 + seed, up * 9.0 - t * 3.4));
		float edge = up + (rising - 0.5) * 0.12 * height / 0.3;
		float body = 1.0 - smoothstep(top * 0.4, top, edge);
		// Parted all the way down (thin veils between the tongues), wholly so toward the tips.
		body *= mix(0.3 + 0.4 * (1.0 - smoothstep(0.0, 0.25, up / max(top, 0.01))), 1.0, tongues);
		body *= mix(1.0, tongues, smoothstep(0.3, 0.8, up / max(top, 0.01)));
		// Each tongue brightest in its heart, dimmer at its edges and as it thins out upward.
		body *= 0.55 + 0.45 * (1.0 - smoothstep(0.2, 1.0, up / max(top, 0.01)));
		// The burner's line: a thin blue-white seam where the gas lights.
		float burner = (1.0 - smoothstep(0.0, 0.025, up)) * (0.6 + 0.4 * noise(vec2(x * 30.0, t * 4.0)));
		// The flames thin out at the ends of the slot.
		float ends = smoothstep(0.0, 0.08, UV.x) * smoothstep(1.0, 0.92, UV.x);
		float base = smoothstep(0.0, 0.03, up);
		float shape = clamp(body * base, 0.0, 1.0) * ends;
		float heat = shape * (1.0 - 0.7 * up / max(top, 0.01));
		ALBEDO = (flame_colour(heat) * shape + vec3(0.35, 0.55, 1.0) * burner * ends * 0.5) * strength;
	}
}
