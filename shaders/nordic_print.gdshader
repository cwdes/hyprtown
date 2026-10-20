// A sample's footprints (scripts/nordic/traces.gd; docs/research/case_studies_life.md action 11): where a walk comes
// from the offline test server's or the labelled sample's records (scripts/provenance.gd), its prints are pale chalk
// dust, matte, instead of damp (nordic_print_damp.gdshader), so a demo's walk never reads as a real one. One MultiMesh
// of flat cards laid along the steps; INSTANCE_CUSTOM carries each print's state, set by the script:
//   r  how fresh it still is, 1 just trodden to 0 gone (the card is then dropped);
//   g  1 (a sample's; the damp shader ignores it);
//   b  1 for a left foot (the sole is mirrored), 0 for a right;
//   a  a per-print seed (the tread's breaks differ).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 chalk : source_color = vec3(0.74, 0.73, 0.7);

varying vec4 state;

void vertex() {
	state = INSTANCE_CUSTOM;
}

float print_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// A shoe's outline in the card's UV (x across, y from the heel at 0 to the toe at 1), as a field: above 0 inside it,
// rising to 1 at the heart of the ball of the foot and of the heel.
float sole(vec2 uv, float left) {
	float x = (uv.x - 0.5) * (left > 0.5 ? -1.0 : 1.0);
	// The ball of the foot, wider and a little to the inside, and the toe.
	float fore = 1.0 - length(vec2((x + 0.04) / 0.36, (uv.y - 0.66) / 0.3));
	// The heel, a rounded block.
	float back = 1.0 - length(vec2(x / 0.3, (uv.y - 0.17) / 0.14));
	return max(fore, back);
}

void fragment() {
	float wet = clamp(state.r, 0.0, 1.0);
	float field = sole(UV, state.b);
	// A tread: rows of small breaks across the sole, so it is not a flat stamp.
	float tread = 0.75 + 0.25 * step(0.35, print_hash(floor(UV * vec2(7.0, 18.0)) + state.a * 17.0));
	// It dries from its edges in: the outline shrinks toward the heart of each pad as it goes.
	float dry = (1.0 - wet) * 0.8;
	float shape = smoothstep(dry, dry + 0.15, field);
	ALBEDO = chalk;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	ALPHA = clamp(shape * tread * 0.45 * wet, 0.0, 1.0);
}
