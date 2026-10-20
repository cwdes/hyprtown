shader_type spatial;
// The waterfall (scripts/nordic/falls.gd): white water pouring off the fjord's wall. Its streaks are carried down at the
// water's own speed (it leaves the lip slowly and falls ever faster, so they stretch as it falls), in three sizes:
// broad sheets, ropes, and fine fibres; the sheet is torn at its edges and opens into holes as it falls, and turns white
// where the rock catches it. As a veil (`veil` 1) it is the spray in front of the lower fall: soft, thin and drifting;
// as a curtain (`veil` 2), the water thrown back up where the sheets strike the pool.
// Lit by the scene's sun and sky like the rock round it (white water scatters light, so it wraps round), drawn from the
// front only (the sun behind the wall never shines on its back; shadow lookups on layers of water cost more than they
// show), with a little of its own glow on top (the light sets `light_color` for each mood), so it never goes dark. Motion is
// the shader's own (TIME). UV: x across the strand, y metres below the lip (the river above it: negative); COLOR.r how far
// it has fallen (0..1), COLOR.g where the rock has caught it.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert_wrap, specular_schlick_ggx, shadows_disabled;

uniform sampler2D streaks : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 light_color : source_color = vec3(0.78, 0.82, 0.86);
uniform vec3 deep_color : source_color = vec3(0.17, 0.21, 0.22);
uniform vec3 foam : source_color = vec3(0.93, 0.95, 0.96);
uniform float opacity = 1.0;
uniform float veil = 0.0;
uniform float lip_height = 66.0;
// How fast the water leaves the lip (m/s), how fast it falls (m/s2), and how fast the river slides to the lip (m/s).
uniform float launch = 1.8;
uniform float gravity = 9.8;
uniform float river_speed = 2.5;
uniform float across_repeat = 2.6;
// How much light of its own it has (times light_color).
uniform float glow = 0.3;
// The curtain (`veil` 2) where the sheets strike the pool: water thrown up off the impact (m/s at the water), rising
// slower as it climbs and falling back, white, torn at its top. UV.y is its height over the water (m).
uniform float throw_speed = 6.5;
uniform float curtain_height = 2.0;

// Seconds the water takes to fall `drop` metres from the lip.
float travel(float drop) {
	return (sqrt(launch * launch + 2.0 * gravity * drop) - launch) / gravity;
}

void fragment() {
	float u = UV.x;
	float drop = UV.y;
	float along = COLOR.r;
	float caught = COLOR.g;
	float t = drop > 0.0 ? travel(drop) : drop / river_speed;
	// Coordinates that move with the water.
	float phase = t - TIME;
	float s1 = texture(streaks, vec2(u * across_repeat * 0.5, phase * 0.32)).r;
	float s2 = texture(streaks, vec2(u * across_repeat * 1.3 + 0.31, phase * 0.55 + 0.17)).r;
	float s3 = texture(streaks, vec2(u * across_repeat * 4.0 + 0.62, phase * 1.1 + 0.4)).r;
	// Clumps of water (the "rockets" a tall fall throws), short and quick.
	float s4 = texture(streaks, vec2(u * across_repeat * 2.2 + 0.13, phase * 5.0 + 0.71)).r;
	float alpha;
	vec3 color;
	if (veil > 1.5) {
		// Thrown water: streaks rising off the impact, slowing as they climb (the time to climb h at throw_speed), so
		// they bunch and tear near the top; densest at the water, thinning upward, its top edge ragged and moving.
		float h = max(drop, 0.0);
		float rise = throw_speed * throw_speed - 2.0 * gravity * min(h, curtain_height);
		float climb = (throw_speed - sqrt(max(rise, 0.0))) / gravity;
		float up = climb - TIME * 0.55;
		float c1 = texture(streaks, vec2(u * 3.1, up * 0.9)).r;
		float c2 = texture(streaks, vec2(u * 7.3 + 0.41, up * 1.7 + 0.2)).r;
		float c3 = texture(streaks, vec2(u * 5.0 + 0.7, TIME * 0.04)).r;
		// A ragged top (each jet of thrown water its own height, slowly changing), thick only near the water.
		float top = curtain_height * (0.3 + 0.7 * smoothstep(0.25, 0.75, c3));
		float body = (1.0 - smoothstep(0.0, top, h)) * smoothstep(0.0, 0.3, u) * smoothstep(1.0, 0.7, u);
		float jets = smoothstep(0.32, 0.6, c1 * 0.6 + c2 * 0.5);
		alpha = opacity * body * body * jets;
		color = mix(deep_color, foam, 0.6 + 0.4 * jets);
	} else if (veil > 0.5) {
		// Spray: soft, slow (it drifts, it doesn't fall), thin, fading in below its top and out at its sides.
		float soft = texture(streaks, vec2(u * 0.8 + TIME * 0.01, drop * 0.012 - TIME * 0.05)).r;
		float soft2 = texture(streaks, vec2(u * 1.7 + 0.5, drop * 0.03 - TIME * 0.11)).r;
		float side = smoothstep(0.0, 0.35, u) * smoothstep(1.0, 0.65, u);
		alpha = opacity * side * smoothstep(0.35, 0.75, soft * 0.6 + soft2 * 0.5) * smoothstep(18.0, 34.0, drop);
		alpha *= 0.55 + 0.45 * smoothstep(0.6, 1.0, along);
		color = foam;
	} else {
		float rope = s1 * 0.4 + s2 * 0.35 + s3 * 0.3 + s4 * 0.25;
		// Torn edges, wider and raggeder as it falls; holes open in it lower down, except where the rock holds it.
		float tear = 0.14 + 0.24 * along;
		float edge = smoothstep(0.0, tear, u + (s4 - 0.5) * 0.35 + (s2 - 0.5) * 0.2)
			* smoothstep(1.0, 1.0 - tear, u - (s3 - 0.5) * 0.35 - (s4 - 0.5) * 0.2);
		float holes = smoothstep(0.3 + 0.25 * along * (1.0 - caught), 0.5, rope + 0.12);
		float white = smoothstep(0.28, 0.66, rope * 0.9 + along * 0.3 + caught * 0.35);
		// Thicker and thinner falls of water side by side across the sheet, slowly changing.
		float bands = texture(streaks, vec2(u * 0.45 + 0.2, phase * 0.06 + 0.5)).r;
		float thick = smoothstep(0.32, 0.62, bands);
		white *= mix(0.7, 1.0, thick);
		// White water is brightest in its clumps.
		color = mix(deep_color, foam, white) * (0.88 + 0.2 * s4);
		alpha = opacity * edge * holes * mix(0.45, 1.0, white) * mix(0.55, 1.0, thick);
		// Clear and glassy where it comes over the lip, white within a few metres.
		alpha *= drop > 0.0 ? smoothstep(-0.2, 1.2, drop) * 0.6 + 0.4 : 0.85;
		// Into the pool: it dissolves into the churn.
		alpha *= 1.0 - smoothstep(0.96, 1.0, along) * 0.7;
	}
	ALBEDO = color;
	EMISSION = color * light_color * glow;
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
