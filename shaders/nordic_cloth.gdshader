shader_type spatial;
// Cloth that answers the wind (docs/research/case_studies_life.md, action 13; DECISIONS 114): the Nordic bodies' cloth
// (Genesis's wool coat, the Mailman's oilskin poncho, Builder's canvas apron) drawn as the glTF's own material draws it
// (scripts/characters/nordic.gd: a colour, a tiling colour map, the baked occlusion in the vertex colours, a tiling
// normal map), and moved by the one wind (shaders/nordic_wind.gdshaderinc, the gust the trees sway in, on the shared
// clock): the hem lifts and swings downwind in a gust and settles in a lull, with a quicker flutter along its edge; the
// top, where the cloth lies on the shoulders, does not move. Skinning happens before this, so VERTEX is the posed body.
// Indoors (`cloth_wind` 0, scripts/characters/cloth_wind.gd) it hangs still. Nature only: the wind stands for nothing.
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

#include "res://shaders/nordic_wind.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_depth = 1.0;
uniform bool has_normal_map = true;
uniform float roughness = 0.9;
uniform float specular = 0.5;
// Where the cloth moves (the body's own height, metres): not at all above `still_above`, fully from `free_below` down;
// how far its hem swings at most (metres) in a full gust.
uniform float still_above = 1.0;
uniform float free_below = 0.2;
uniform float reach = 0.04;
// Out in the wind (1) or sheltered indoors (0): per body.
instance uniform float cloth_wind = 1.0;

void vertex() {
	float free = smoothstep(still_above, free_below, VERTEX.y);
	if (free > 0.0 && cloth_wind > 0.0) {
		vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		// The wind in the body's own frame (rotation and a uniform scale: the transpose turns a direction back).
		vec3 wind = normalize(transpose(mat3(MODEL_MATRIX)) * vec3(NORDIC_WIND.x, 0.0, NORDIC_WIND.y));
		float gust = nordic_gust(world.xz, nordic_time);
		// The leeward side billows out, the windward side is pressed in less.
		float side = clamp(0.6 + 0.4 * dot(NORMAL, wind), 0.25, 1.0);
		float sway = (0.3 + 0.7 * gust) * (0.75 + 0.25 * sin(nordic_time * 1.7 + world.x * 0.9 + world.z * 0.7));
		float flutter = sin(nordic_time * (6.5 + 3.0 * gust) + VERTEX.x * 11.0 + VERTEX.z * 9.0 + VERTEX.y * 7.0) * (0.15 + 0.25 * gust);
		float amount = reach * free * free * cloth_wind * side;
		VERTEX += wind * amount * (sway + flutter * 0.35);
		// A hem blown out rises a little as it swings.
		VERTEX.y += amount * sway * 0.35;
	}
}

void fragment() {
	vec4 colour = albedo * texture(albedo_map, UV);
	// Out in the rain (the weather's wetness, scripts/nordic/weather.gd; not indoors) the cloth darkens and takes a
	// sheen: the Mailman's oilskin, whose hood is always up, shines wet.
	float soaked = clamp(nordic_weather.y, 0.0, 1.0) * cloth_wind;
	ALBEDO = colour.rgb * COLOR.rgb * mix(1.0, 0.72, soaked);
	ROUGHNESS = mix(roughness, min(roughness, 0.32), soaked);
	SPECULAR = specular;
	if (has_normal_map) {
		NORMAL_MAP = texture(normal_map, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
}
