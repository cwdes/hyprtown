shader_type spatial;
// A photographed surface (albedo x tint, normal map, ARM: occlusion, roughness, metallic, as ORMMaterial3D draws it)
// that the light can wet (LOOK_PLAYBOOK action 4; Lagarde, "Water drop 3b: physically based wet surfaces"). Three
// states, from one wetness field: dry; damp (a porous surface darkens to `wet_darken` of its colour and its roughness
// falls to a soft sheen, `damp_roughness`, its relief kept); and standing water in the pools (a film at the water's
// roughness, `wet_roughness`, flat over the boards' relief, so it carries the sky and the lamps as streaks).
// The decks' and boardwalks' weathered timber and the outdoor concrete (scripts/nordic/materials.gd wet_surface()).
// How wet comes from the light (scripts/nordic/light.gd's `shaders` table: `wetness`), how much rain reaches this
// surface from `exposure` (0 keeps it dry) and from the rain map (scripts/nordic/rain_map.gd): dry in a roof's or a
// shelter, with the rain's slant, wettest along the drip line just outside it and toward a deck's open
// edges, drier and duller down a boardwalk's worn middle. Only what faces up holds water. The pools are organic: three
// scales of noise (Materials.blotches()), each turned and warped by the largest so no tiling shows at any distance,
// the boards' grooves and gaps (the photograph's dark lines) holding water first, and long streaks along the grain.
// UVs are the mesh's (the decks: one tile per UV unit) or, with `triplanar`, projected in world space (the concrete).
// The weather (scripts/nordic/weather.gd, nordic_weather.gdshaderinc) soaks it further: the wetness rises toward
// soaked over a minute or two of rain and dries slowly after, the pools grow out from the field's low spots, and while
// it rains, rings spread in the pools that are open to it.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_weather.gdshaderinc"

uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_texture : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform vec3 uv_scale = vec3(1.0);
uniform bool triplanar = false;
uniform float triplanar_sharpness = 4.0;

uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float exposure : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D blotches : filter_linear_mipmap, repeat_enable;
uniform float wet_darken : hint_range(0.0, 1.0) = 0.6;
// The pools' film, and the damp boards' sheen between them.
uniform vec2 wet_roughness = vec2(0.08, 0.16);
uniform vec2 damp_roughness = vec2(0.32, 0.48);
// How much of the surface stands in pools, at full wetness.
uniform float pool_share : hint_range(0.0, 1.0) = 0.22;
// How damp a sheltered surface stays (a share of the open's).
uniform float sheltered_damp : hint_range(0.0, 1.0) = 0.5;
// scripts/nordic/rain_map.gd: r the highest surface over each cell (height / 100), the walk map the foot traffic,
// both over rain_rect (x, z, width, depth; a width of 0: no map, open to the rain everywhere).
uniform sampler2D rain_map : filter_linear, repeat_disable;
uniform sampler2D walk_map : filter_linear, repeat_disable;
uniform vec4 rain_rect = vec4(0.0);
// Which way the rain drifts as it falls (x, z per metre of fall): with the south-westerly (nordic_wind.gdshaderinc).
uniform vec2 rain_slant = vec2(0.22, -0.22);

const bool DEBUG_RAIN = false;
const float LOW_MIP = 6.0;
varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 triplanar_pos;
varying vec3 triplanar_weights;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (triplanar) {
		// As BaseMaterial3D's world triplanar: tangents from the world normal.
		vec3 n = world_normal;
		TANGENT = vec3(0.0, 0.0, -1.0) * abs(n.x) + vec3(1.0, 0.0, 0.0) * abs(n.y) + vec3(1.0, 0.0, 0.0) * abs(n.z);
		TANGENT = inverse(mat3(MODEL_MATRIX)) * normalize(TANGENT);
		BINORMAL = vec3(0.0, 1.0, 0.0) * abs(n.x) + vec3(0.0, 0.0, -1.0) * abs(n.y) + vec3(0.0, 1.0, 0.0) * abs(n.z);
		BINORMAL = inverse(mat3(MODEL_MATRIX)) * normalize(BINORMAL);
		triplanar_weights = pow(abs(n), vec3(triplanar_sharpness));
		triplanar_weights /= dot(triplanar_weights, vec3(1.0));
		triplanar_pos = world_pos * uv_scale * vec3(1.0, -1.0, 1.0);
	} else {
		UV = UV * uv_scale.xy;
	}
}

vec4 sample_map(sampler2D map, vec2 uv) {
	if (triplanar) {
		return texture(map, triplanar_pos.zy) * triplanar_weights.x + texture(map, triplanar_pos.xz) * triplanar_weights.y
			+ texture(map, triplanar_pos.xy) * triplanar_weights.z;
	}
	return texture(map, uv);
}

vec2 turn(vec2 p, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// The highest surface over (x, z), m (far below anything when there is no map, or outside it).
float shelter_top(vec2 p) {
	vec2 uv = (p - rain_rect.xy) / rain_rect.zw;
	if (rain_rect.z <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return -1000.0;
	}
	return texture(rain_map, uv).r * 100.0;
}

// The map's low frequencies: each plank of the photograph leans a little its own way, which a water film or a damp
// sheen shows as a board-sized patch of brighter or darker sky (the deck's blocky "checker").
vec4 sample_map_low(sampler2D map, vec2 uv) {
	if (triplanar) {
		return textureLod(map, triplanar_pos.zy, LOW_MIP) * triplanar_weights.x
			+ textureLod(map, triplanar_pos.xz, LOW_MIP) * triplanar_weights.y
			+ textureLod(map, triplanar_pos.xy, LOW_MIP) * triplanar_weights.z;
	}
	return textureLod(map, uv, LOW_MIP);
}

void fragment() {
	vec4 albedo = sample_map(albedo_texture, UV) * albedo_tint;
	vec3 arm = sample_map(arm_texture, UV).rgb;
	vec3 normal_map = sample_map(normal_texture, UV).rgb;
	float rough = arm.g * roughness;
	vec2 p = world_pos.xz;

	// How open to the rain: eight taps round this point, shifted up-wind by the rain's slant, each open when nothing
	// stands more than a few centimetres over this surface there. Soft, a metre or so wide, at a roof's edge. The
	// taps that fall off this surface's own edge (a much lower top) say how near an open edge it lies.
	float open = 1.0;
	float edge = 0.0;
	float walk = 0.0;
	if (rain_rect.z > 0.0) {
		open = 0.0;
		vec2 upwind = -rain_slant * 1.4;
		for (int k = 0; k < 8; k++) {
			float a = float(k) * 0.785398 + 0.4;
			vec2 tap = p + upwind + vec2(cos(a), sin(a)) * (k % 2 == 0 ? 0.55 : 0.3);
			float top = shelter_top(tap);
			open += 1.0 - smoothstep(0.06, 0.3, top - world_pos.y);
			edge += 1.0 - smoothstep(0.25, 0.6, world_pos.y - top);
		}
		open /= 8.0;
		// Off the surface on at least one side within half a metre: 1 - (the share of taps on something as high).
		edge = 1.0 - edge / 8.0;
		vec2 walk_uv = (p - rain_rect.xy) / rain_rect.zw;
		walk = texture(walk_map, walk_uv).r;
	}
	// The drip line: just outside a shelter, where its edge sheds water.
	float here_open = 1.0 - smoothstep(0.06, 0.3, shelter_top(p) - world_pos.y);
	float drip = here_open * smoothstep(0.15, 0.6, 1.0 - open) * (1.0 - smoothstep(0.75, 1.0, 1.0 - open));
	open = smoothstep(0.1, 0.9, open);

	// Where water stands: up-facing, in organic pools at three scales, none of them on a grid: each turned by its own
	// angle and warped by the largest, so their repeats never line up.
	float up = smoothstep(0.55, 0.9, world_normal.y);
	vec2 warp = (texture(blotches, turn(p, 0.61) / 31.0).rg - 0.5) * 4.0;
	float broad = texture(blotches, turn(p + warp, 0.61) / 13.7).r;
	float middle = texture(blotches, turn(p + warp * 0.6, 2.27) / 4.3 + vec2(0.37, 0.71)).g;
	float fine = texture(blotches, turn(p, -1.13) / 1.37 + vec2(0.13, 0.29)).g;
	// The boards' grooves and gaps and the concrete's pores: the photograph's dark lines, which water fills first.
	float luma = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
	float grooves = 1.0 - smoothstep(0.06, 0.24, luma);
	// The field: broad pools, their ragged edges, water in the grooves, along the drip line and toward an open edge;
	// less where feet wear a track.
	float field = broad * 0.62 + middle * 0.3 + fine * 0.14 + grooves * 0.16 + drip * 0.3 + edge * 0.1 - walk * 0.3;
	// The weather's wetness over the light's, and the pools spreading out from the field's low spots as it soaks.
	float wet_now = nordic_wetness(wetness, 0.9);
	float share = pool_share + 0.28 * clamp(nordic_weather.y, 0.0, 1.0);
	// Under a shelter the boards stay a little damp from the air and the rain blown in, never pooled.
	float rain = wet_now * exposure * up * mix(sheltered_damp, 1.0, open);
	// Pools: the top pool_share of the field (at full wetness), soft-edged.
	float pool_from = 0.705 - 0.45 * share - 0.1 * (wet_now - 0.5);
	float pool = smoothstep(pool_from, pool_from + 0.12, field) * smoothstep(0.25, 0.6, rain) * open;
	// Damp: most of what the rain reaches, a little drier on the worn track and the field's low points.
	float damp = rain * mix(0.55, 1.0, smoothstep(0.25, 0.75, field)) * (1.0 - 0.2 * walk);
	float soak = clamp(max(damp, pool) * (0.9 + 0.2 * grooves), 0.0, 1.0);

	ALBEDO = albedo.rgb * mix(1.0, wet_darken, soak);
	// Damp boards keep their relief and take a soft sheen; the pools are water, flat and glossy.
	float sheen = mix(damp_roughness.y, damp_roughness.x, fine);
	float wet_rough = mix(rough, min(rough, sheen), smoothstep(0.05, 0.3, damp));
	ROUGHNESS = mix(wet_rough, mix(wet_roughness.x, wet_roughness.y, fine), pool);
	METALLIC = arm.b * metallic;
	AO = arm.r;
	AO_LIGHT_AFFECT = 0.0;
	// Wet boards keep their grain but not their planks' lean, so the sheen and the pools run on across them.
	vec2 lean = sample_map_low(normal_texture, UV).xy - 0.5;
	NORMAL_MAP = vec3(normal_map.xy - lean * smoothstep(0.05, 0.3, max(damp, pool)), normal_map.z);
	NORMAL_MAP_DEPTH = mix(mix(1.0, 0.75, damp), 0.08, pool);
	// While it rains, rings spread in the pools the rain reaches (nordic_weather.gdshaderinc).
	float ringing = pool * open * exposure;
	float pixel = length(fwidth(p));
	if (nordic_weather.x > 0.001 && ringing > 0.01) {
		vec2 s = nordic_rain_ripples(p, nordic_time, nordic_weather.x, 0.3, pixel);
		NORMAL = normalize(NORMAL - (VIEW_MATRIX * vec4(s.x, 0.0, s.y, 0.0)).xyz * 0.16 * ringing);
	}
	if (DEBUG_RAIN) { ALBEDO = vec3(open, walk, pool); ROUGHNESS = 1.0; }
}
