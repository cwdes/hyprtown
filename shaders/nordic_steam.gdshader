// Steam off a warm mug (scripts/nordic/traces.gd; docs/research/case_studies_life.md action 11): two or three thin wisps
// rising and curling over the cup, thinning as they climb. A trace, not decoration: the script sets `amount` from a real
// record (a run of the hall's contractor that finished within the last half hour), so how much steam there is says how
// long ago the work ended, and with no record there is none (the node is hidden).
//
// A card turned about its upright to face the eye (so it has no edge-on moment), its UV y running up from the cup's rim.
// Lit by the room like the air in it (a pale, slightly blue-grey mist), never glowing. On the shared clock
// (`nordic_time`, scripts/nordic/wind.gd), so a still render holds it.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_disabled;

#include "res://shaders/nordic_wind.gdshaderinc"

// 0 none (fully faded), 1 a cup just poured.
uniform float amount = 1.0;
uniform vec3 colour : source_color = vec3(0.86, 0.88, 0.9);
// The most a wisp's heart covers (thin: steam is barely there).
uniform float density = 0.75;
// How fast it rises (UV heights per second).
uniform float rise = 0.22;

void vertex() {
	// Face the camera about the card's own upright.
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 to_eye = CAMERA_POSITION_WORLD - centre;
	vec3 side = normalize(cross(up, to_eye) + vec3(1e-5, 0.0, 0.0));
	float width = length(MODEL_MATRIX[0].xyz);
	float height = length(MODEL_MATRIX[1].xyz);
	vec3 world_pos = centre + side * VERTEX.x * width + up * VERTEX.y * height;
	mat4 to_model = inverse(MODEL_MATRIX);
	VERTEX = (to_model * vec4(world_pos, 1.0)).xyz;
	NORMAL = normalize((to_model * vec4(normalize(to_eye), 0.0)).xyz);
}

float steam_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float steam_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(steam_hash(i), steam_hash(i + vec2(1.0, 0.0)), u.x),
		mix(steam_hash(i + vec2(0.0, 1.0)), steam_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	float t = nordic_time;
	float y = 1.0 - UV.y;   // 0 at the rim, 1 at the top
	float x = UV.x - 0.5;
	// Each wisp: a thin column that sways more the higher it rises, broken into puffs drifting up it.
	float cover = 0.0;
	for (int k = 0; k < 3; k++) {
		float fk = float(k);
		float sway = (steam_noise(vec2(y * 1.8 - t * rise * 1.4 + fk * 7.1, fk * 3.3)) - 0.5) * (0.06 + 0.8 * y * y);
		float centre_x = (fk - 1.0) * 0.05 * (1.0 - y) + sway;
		float width = 0.03 + 0.09 * y;
		float column = exp(-pow((x - centre_x) / width, 2.0));
		float puffs = smoothstep(0.35, 0.85, steam_noise(vec2((x - centre_x) * 5.0 + fk * 11.0, y * 3.5 - t * rise * 4.0)));
		cover += column * mix(0.35, 1.0, puffs) * (0.7 + 0.3 * fk / 2.0);
	}
	// Born just over the rim, thinning to nothing as it climbs; and less of it the longer since the work ended (the
	// wisps shorten as well as thin).
	float reach = mix(0.35, 1.0, amount);
	float along = smoothstep(0.0, 0.08, y) * (1.0 - smoothstep(reach * 0.45, reach, y));
	ALBEDO = colour;
	// Steam scatters the room's light a little: a touch of its own so it reads against a pale bench, never a glow.
	EMISSION = colour * 0.3;
	ALPHA = clamp(cover * along * density * amount, 0.0, 1.0);
}
