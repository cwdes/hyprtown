// The Nordic sky's drifting low cloud (scripts/nordic/clouds.gd; LOOK_PLAYBOOK action 22): torn scud on a level deck at
// the sky display's height, drawn out along the world's wind and carried along it. One field for the sky
// (nordic_sky.gdshader), the sea's mirror of it (nordic_sea.gdshader) and the sky display's veil
// (nordic_sky_display.gdshader), so all three move together. The constants are clouds.gd's; cover() there is the same
// sum on the CPU. The clock and the eye are global uniforms (project.godot), set by scripts/nordic/sky_display.gd.

global uniform float nordic_cloud_time;
global uniform vec3 nordic_eye;
// The cloud map (Clouds.texture()): r the coarse shapes, g the finer tearing.
uniform sampler2D cloud_map : hint_default_black, filter_linear_mipmap, repeat_enable;

const float NORDIC_CLOUD_HEIGHT = 215.0;
const vec2 NORDIC_CLOUD_WIND = vec2(0.7071, -0.7071);
const float NORDIC_CLOUD_SPEED = 9.0;
const vec2 NORDIC_CLOUD_SPAN = vec2(2800.0, 1800.0);
const float NORDIC_CLOUD_DETAIL = 5.5;
const vec2 NORDIC_CLOUD_DETAIL_OFFSET = vec2(0.37, 0.61);
const float NORDIC_CLOUD_TEAR = 0.45;
const float NORDIC_CLOUD_LO = 0.55;
const float NORDIC_CLOUD_HI = 0.86;
const float NORDIC_CLOUD_EVOLVE = 0.35;
const float NORDIC_CLOUD_SPELL = 0.22;
const vec2 NORDIC_CLOUD_SPELL_OFFSET = vec2(0.13, 0.77);
const float NORDIC_CLOUD_SPELL_LO = 0.4;
const float NORDIC_CLOUD_SPELL_HI = 0.6;
const float NORDIC_CLOUD_NEAR_BEGIN = 250.0;
const float NORDIC_CLOUD_NEAR_END = 600.0;
const float NORDIC_CLOUD_FADE_BEGIN = 1800.0;
const float NORDIC_CLOUD_FADE_END = 6000.0;

// The deck over `p` (world x, z): x how cloudy (0 clear, 1 a dense heart), y the finer channel there (the cloud's own
// lumps, for its shading).
vec2 nordic_cloud(vec2 p) {
	vec2 nordic_side = vec2(-NORDIC_CLOUD_WIND.y, NORDIC_CLOUD_WIND.x);
	vec2 q = p - NORDIC_CLOUD_WIND * NORDIC_CLOUD_SPEED * nordic_cloud_time;
	vec2 f = vec2(dot(q, NORDIC_CLOUD_WIND), dot(q, nordic_side)) / NORDIC_CLOUD_SPAN;
	float base = texture(cloud_map, f).r;
	vec2 e = p - NORDIC_CLOUD_WIND * NORDIC_CLOUD_SPEED * (1.0 + NORDIC_CLOUD_EVOLVE) * nordic_cloud_time;
	vec2 fe = vec2(dot(e, NORDIC_CLOUD_WIND), dot(e, nordic_side)) / NORDIC_CLOUD_SPAN;
	float detail = texture(cloud_map, fe * NORDIC_CLOUD_DETAIL + NORDIC_CLOUD_DETAIL_OFFSET).g;
	// Spells of scud and of clearer sky, some minutes each as they pass.
	float spell = smoothstep(NORDIC_CLOUD_SPELL_LO, NORDIC_CLOUD_SPELL_HI,
		texture(cloud_map, f * NORDIC_CLOUD_SPELL + NORDIC_CLOUD_SPELL_OFFSET).g);
	return vec2(smoothstep(NORDIC_CLOUD_LO, NORDIC_CLOUD_HI, base + (detail - 0.5) * NORDIC_CLOUD_TEAR) * spell, detail);
}

// The cloud the ray from `origin` along `dir` (normalised) meets at the deck: x how much, y its lumps. It shows only
// from some hundreds of metres out (a plane overhead would read as a pasted sheet; scud is seen in the distance, low in
// the sky) and fades into the haze with distance.
vec2 nordic_cloud_ray(vec3 origin, vec3 dir) {
	float rise = NORDIC_CLOUD_HEIGHT - origin.y;
	if (dir.y < 0.003 || rise <= 0.0) {
		return vec2(0.0);
	}
	float t = rise / dir.y;
	vec2 c = nordic_cloud(origin.xz + dir.xz * t);
	float shown = smoothstep(NORDIC_CLOUD_NEAR_BEGIN, NORDIC_CLOUD_NEAR_END, t)
		* (1.0 - smoothstep(NORDIC_CLOUD_FADE_BEGIN, NORDIC_CLOUD_FADE_END, t));
	return vec2(c.x * shown, c.y);
}

// `sky` with the cloud over it: a veil darker than the sky behind it (`shade` of it at the heart, toward the light's
// `tone`), thin at its torn edges, lumpy in its heart. Relative to the sky, so it never reads as a pale patch pasted on a
// darker one.
vec3 nordic_cloud_over(vec3 sky, vec2 cloud, float amount, vec3 tone, float shade, float energy) {
	float heart = clamp(smoothstep(0.15, 0.9, cloud.x) * (0.6 + 1.2 * (cloud.y - 0.5)), 0.0, 1.0);
	vec3 body = mix(sky, tone * energy, 0.45) * mix(1.0, shade, heart);
	return mix(sky, body, clamp(cloud.x * amount, 0.0, 1.0));
}
