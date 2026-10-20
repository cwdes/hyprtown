// A damp footprint (scripts/nordic/traces.gd; the sample's chalk prints are nordic_print.gdshader): water darkens wood and
// stone by soaking in, so the print multiplies what is under it rather than painting a colour over it, and reads on pale
// boards and dark weathered ones alike. INSTANCE_CUSTOM as nordic_print.gdshader's: r how wet it still is (1 just
// trodden, 0 dry), b 1 for a left foot, a a per-print seed. It dries from its edges in, paling as it goes.
shader_type spatial;
render_mode blend_mul, unshaded, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// How much of the light a fresh print's heart keeps (0.5: half as bright as the dry surface round it).
uniform float soak = 0.5;

varying vec4 state;

void vertex() {
	state = INSTANCE_CUSTOM;
}

float print_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// The shoe's outline as a field (nordic_print.gdshader sole()).
float sole(vec2 uv, float left) {
	float x = (uv.x - 0.5) * (left > 0.5 ? -1.0 : 1.0);
	float fore = 1.0 - length(vec2((x + 0.04) / 0.36, (uv.y - 0.66) / 0.3));
	float back = 1.0 - length(vec2(x / 0.3, (uv.y - 0.17) / 0.14));
	return max(fore, back);
}

void fragment() {
	float wet = clamp(state.r, 0.0, 1.0);
	float field = sole(UV, state.b);
	float tread = 0.8 + 0.2 * step(0.35, print_hash(floor(UV * vec2(7.0, 18.0)) + state.a * 17.0));
	float dry = (1.0 - wet) * 0.8;
	float shape = smoothstep(dry, dry + 0.15, field);
	float darken = shape * tread * (0.4 + 0.6 * wet);
	ALBEDO = mix(vec3(1.0), vec3(soak), darken);
}
