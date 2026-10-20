shader_type spatial;
// A far boat's wake on the open sea (scripts/nordic/sea_life.gd; DECISIONS 114): a long quad laid on the water behind
// the boat (UV.y 0 at its stern, 1 far behind it; UV.x across), drawing the two arms of the V spreading from the stern
// and the churned strip straight behind, pale foam fading the further back it is. `strength` fades the whole wake in
// and out as the boat comes and goes. Nature, or near enough: a fisherman far out stands for nothing in the world.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform float strength = 1.0;
uniform vec3 foam : source_color = vec3(0.74, 0.78, 0.8);
// The V's half-angle as a share of the quad's half-width at its far end.
uniform float spread = 0.9;

void fragment() {
	float along = UV.y;
	float across = abs(UV.x - 0.5) * 2.0;
	float arm = along * spread;
	float width = 0.03 + 0.05 * along;
	float v = 1.0 - smoothstep(0.0, width, abs(across - arm));
	// The churned strip behind the stern, broadening and fading quickly.
	float strip = (1.0 - smoothstep(0.0, 0.08 + 0.15 * along, across)) * (1.0 - smoothstep(0.0, 0.45, along));
	float fade = (1.0 - smoothstep(0.2, 1.0, along)) * smoothstep(0.0, 0.03, along);
	float alpha = max(v * 0.55, strip * 0.6) * fade * strength;
	ALBEDO = foam;
	ALPHA = clamp(alpha, 0.0, 0.7);
}
