shader_type spatial;
// The glass of Builder's app model (scripts/nordic/interiors/builders_hall.gd): small cubes of warm-lit glass, drawn
// additively so they read as a translucent glowing volume in any order (no sorting), each face faint in the middle
// and bright along its edges, like light caught in the bevels of real glass blocks. Faces carry 0..1 UVs.
// `glow` scales it all (the model is calm and steady; nothing in it moves).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.72, 0.42, 1.0);
uniform float glow = 1.0;
uniform float body = 0.05;
uniform float edge = 0.9;
uniform float edge_width = 0.06;

void fragment() {
	vec2 d = min(UV, 1.0 - UV);
	float border = min(d.x, d.y);
	float line = 1.0 - smoothstep(0.0, edge_width, border);
	// Faces seen edge-on gather more light, as glass does at a grazing angle.
	float grazing = 1.0 - abs(dot(NORMAL, VIEW));
	float level = body * (0.6 + 0.8 * grazing) + edge * line * line;
	ALBEDO = tint.rgb * level * glow;
}
