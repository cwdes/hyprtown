shader_type spatial;
// The white water where the waterfall lands (scripts/nordic/falls.gd's Churn): a low mound of aerated water over the
// plunge pool, heaving slowly, its foam boiling up at the impact and carried out over the pool in torn sheets, thinning
// to lace and gone at its rim; the sea under it (shaders/nordic_sea.gdshader's falls foam) carries the foam on from
// there. Lit by the scene's sun and sky like the falling water (white water scatters light, so it wraps round), with a
// little light of its own (`light_color`, set for each mood) so it never goes grey. Soft where it meets the rock (the
// depth behind it). All motion is the shader's (TIME), and slow: nothing flickers or swims.
// UV: x how far out from the impact (0 at its heart, 1 at the rim), y round it (0..1).
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx, shadows_disabled;

uniform sampler2D foam_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform vec3 foam : source_color = vec3(0.92, 0.94, 0.95);
uniform vec3 aerated : source_color = vec3(0.55, 0.64, 0.64);
uniform vec3 light_color : source_color = vec3(0.78, 0.82, 0.86);
uniform float glow = 0.22;
// How high the mound heaves at its heart (m), and how fast the foam moves out (rim radii a second).
uniform float heave = 0.16;
uniform float speed = 0.07;

varying float out_from;

// The foam carried straight out from the heart: the noise laid round the disc (`around` repeats, so it closes on
// itself) and out along it, in two phases of the same flow crossfaded so it never stretches.
float flow(vec2 uv, float around, float out_scale, float t) {
	float p0 = fract(t);
	float p1 = fract(t + 0.5);
	vec2 polar = vec2(uv.y * around, uv.x * out_scale);
	float a = texture(foam_noise, polar - vec2(0.0, p0 * 0.6)).r;
	float b = texture(foam_noise, polar - vec2(0.0, p1 * 0.6) + vec2(0.37, 0.71)).r;
	return mix(a, b, abs(p0 * 2.0 - 1.0));
}

void vertex() {
	out_from = UV.x;
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	// Low at the rim, lumpy at the heart: boils of white water welling up and spreading, slowly (no quick bobbing).
	float swell = texture(foam_noise, world * 0.08 + vec2(TIME * 0.02, -TIME * 0.015)).r;
	float boil = texture(foam_noise, world * 0.22 - vec2(TIME * 0.03, TIME * 0.022)).r;
	float h = 1.0 - smoothstep(0.0, 0.75, UV.x);
	VERTEX.y += heave * h * (0.35 * h + 0.9 * boil * boil + 0.4 * swell);
}

void fragment() {
	vec2 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	float t = TIME * speed * 3.0;
	// Boiling foam at the heart, torn sheets further out, carried outward; finer lace over it; and the boils' own
	// foam, still in the world (where it wells up).
	float boils = texture(foam_noise, world * 0.22 - vec2(TIME * 0.03, TIME * 0.022)).r;
	float boils_fine = texture(foam_noise, world * 0.5 + vec2(TIME * 0.02, -TIME * 0.035)).r;
	// Round the heart the flow's lines would gather to a point: there the boils' own foam, still in the world.
	float spread = smoothstep(0.32, 0.7, UV.x);
	float sheets = mix(boils, flow(UV, 5.0, 1.1, t), spread);
	float lace = mix(boils_fine, flow(UV, 13.0, 2.6, t * 1.4 + 0.3), spread);
	float r = out_from;
	// Sheets of foam, and between them a net of foam lines (the noise's ridges), thinning outward.
	float net = smoothstep(0.78, 0.95, 1.0 - abs(lace * 2.0 - 1.0));
	float cover = smoothstep(0.32 + 0.4 * r, 0.6 + 0.3 * r, sheets * 0.7 + (1.0 - r) * 0.6);
	cover = max(cover, net * (1.0 - smoothstep(0.5, 1.0, r)));
	float heart = 1.0 - smoothstep(0.2, 0.5, r);
	cover = max(cover, heart * (0.85 + 0.15 * boils));
	vec3 color = mix(aerated, foam, cover) * (0.9 + 0.12 * lace + 0.1 * heart);
	// Only its heart is solid white water; out to the rim it thins to the sea's own foam.
	// Beyond its heart the sea's own foam takes over, carried along the pool's flow (nordic_sea.gdshader `pool_flow`), so
	// the mound thins out early rather than spreading its boils over the pool as an even dapple.
	float alpha = mix(0.55, 0.97, cover) * (1.0 - smoothstep(0.3, 0.62, r));
	alpha = max(alpha * mix(0.35, 1.0, cover), heart * 0.95);
	// Soft against the rock and the boulders it laps.
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	behind.xyz /= behind.w;
	alpha *= clamp((VERTEX.z - behind.z) / 0.35, 0.0, 1.0);
	ALBEDO = color;
	EMISSION = color * light_color * glow * cover * (1.0 + 0.6 * heart);
	ROUGHNESS = mix(0.35, 0.75, cover);
	SPECULAR = 0.4;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
