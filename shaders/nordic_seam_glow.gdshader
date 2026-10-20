// The seam's soft glow on the glaze round it (DECISIONS 262; scripts/characters/nordic.gd seam_film): the `SeamGlow`
// film a millimetre off the head (tools/blender/characters/body.py seam_film), its UV.x running from the seam's middle
// (0) to the film's edges (1). Light only: added to what is behind it, a little over the groove (whose own light is
// already there), most just beside it, gone by the edges. A bloom of the seam's own, so the scene's needn't change.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 light : source_color = vec3(1.0);
// Its strength just beside the groove (the seam's own glow is about 1).
uniform float energy = 0.5;
// Where the groove's edge lies on the film (body.py's seam inner / seam_glow), and how much the film adds over it.
uniform float groove = 0.38;
uniform float over_groove = 0.12;

void fragment() {
	float u = clamp(UV.x, 0.0, 1.0);
	float rise = mix(over_groove, 1.0, smoothstep(groove - 0.08, groove + 0.1, u));
	float fade = pow(clamp((1.0 - u) / (1.0 - groove - 0.1), 0.0, 1.0), 2.0);
	ALBEDO = light * energy * min(rise, fade);
}
