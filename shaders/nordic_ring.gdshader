shader_type spatial;
// A ring spreading on the water where a fish rose or a seal went down (scripts/nordic/sea_life.gd): two or three thin
// ripples spreading from the middle of a flat quad and fading as they go, each a pale line (the sky caught on its
// crest) with a darker trough inside it. `age` runs 0 to 1 over the ring's life, per instance. Nature: it stands for
// nothing.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform float age = 1.0;
uniform vec3 crest : source_color = vec3(0.78, 0.81, 0.84);
uniform vec3 trough : source_color = vec3(0.05, 0.08, 0.09);
// How far the first ripple spreads (as a share of the quad's half-width) over the ring's life.
uniform float reach = 0.92;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float alpha = 0.0;
	vec3 colour = crest;
	for (int k = 0; k < 3; k++) {
		float lag = float(k) * 0.16;
		float a = clamp((age - lag) / (1.0 - lag), 0.0, 1.0);
		if (a <= 0.0) {
			continue;
		}
		float radius = reach * sqrt(a);
		float width = 0.025 + 0.05 * a;
		float strength = (1.0 - a) * (1.0 - a) * (1.0 - 0.3 * float(k));
		float line = 1.0 - smoothstep(0.0, width, abs(r - radius));
		float inner = 1.0 - smoothstep(0.0, width * 1.5, abs(r - (radius - width * 1.8)));
		alpha += line * strength * 0.55;
		colour = mix(colour, trough, inner * strength * 0.5);
		alpha += inner * strength * 0.25;
	}
	ALBEDO = colour;
	ALPHA = clamp(alpha, 0.0, 0.7) * (1.0 - smoothstep(0.92, 1.0, r));
}
