shader_type spatial;
// The far mountains round the fjord (scripts/nordic/backdrop.gd): dark blue-grey rock cut by gullies, conifer forest on
// the lower slopes and snow on the high ground, seen through the haze, and bands of low cloud lying across them (02,
// 03, 06): at their feet over the water and again on their flanks, ragged at the edges, so the ranges stand in layers
// with the cloud between them. The cloud is the light's mist colour (scripts/nordic/light.gd), shining by itself as the
// mist sheets do.
// The ranges stand in value planes (LOOK_PLAYBOOK action 9): the first (the height field, COLOR white) darkest and
// sharpest, each range beyond (backdrop.gd RANGES, COLOR.r its plane / 4) paler and bluer, by an aerial perspective of
// its own (`plane_haze`, the haze each plane is seen through, written as the fog so the depth fog doesn't flatten them
// all into one pale plane), and a band of mist lies along the foot of each, so the planes separate as in 03 and 06.
// In the weather's gloom (nordic_weather.z; scripts/nordic/weather.gd) the ranges sink into the rain: thicker haze over
// every plane, the farthest nearly gone, and the cloud lying lower and heavier on their flanks.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_weather.gdshaderinc"

uniform sampler2D blotches : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 rock : source_color = vec3(0.12, 0.135, 0.16);
uniform vec3 forest : source_color = vec3(0.06, 0.085, 0.075);
uniform vec3 snow : source_color = vec3(0.66, 0.69, 0.74);
uniform float snow_line = 470.0;
uniform float forest_line = 260.0;
// The cloud bands: their colour and brightness (the light's mist), the heights (m) of the low band and of the band on
// the flanks, how thick each is, and how much they veil (more on the farther ranges).
uniform vec3 cloud_color : source_color = vec3(0.86, 0.88, 0.91);
uniform float cloud_energy = 0.8;
uniform vec2 cloud_low = vec2(10.0, 95.0);
uniform vec2 cloud_high = vec2(230.0, 330.0);
uniform float cloud_amount = 0.85;
// The aerial perspective by plane: its colour (the light's haze), and how much of it lies over the first plane at its
// near and far edge (by distance) and over the second and third ranges.
uniform vec3 plane_haze : source_color = vec3(0.64, 0.69, 0.74);
uniform vec2 near_haze = vec2(0.1, 0.24);
uniform vec2 far_haze = vec2(0.3, 0.44);
// The mist at a range's foot: its height (m) on the second and the third range, and how dense.
uniform vec2 foot_mist = vec2(110.0, 170.0);
uniform float foot_amount = 0.6;

varying vec3 world_position;
varying vec3 world_normal;
varying float plane;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	plane = COLOR.g > 0.5 ? 1.0 : COLOR.r * 4.0;
}

float band(float y, vec2 span, float ragged) {
	return smoothstep(span.x - ragged, span.x + ragged, y) * (1.0 - smoothstep(span.y - ragged, span.y + ragged * 1.5, y));
}

void fragment() {
	vec3 n = normalize(world_normal);
	if (!FRONT_FACING) {
		n = -n;
	}
	float up = n.y;
	float big = texture(blotches, world_position.xz * 0.0015).r;
	float small = texture(blotches, world_position.xz * 0.012).g;
	float h = world_position.y + (big - 0.5) * 140.0 + (small - 0.5) * 50.0;
	float trees = (1.0 - smoothstep(forest_line - 60.0, forest_line + 40.0, h)) * smoothstep(0.55, 0.8, up);
	// Snow lies in streaks and patches on what is not too steep, the dark rock showing between (03, 06).
	float streak = texture(blotches, vec2(world_position.x + world_position.z, world_position.y * 3.0) * 0.006).g;
	// The snow line rises on the nearer planes (the first range has snow only on its highest tops).
	float line = plane < 1.5 ? snow_line - 150.0 : (plane < 2.5 ? snow_line - 160.0 : snow_line);
	float white = smoothstep(line - 40.0, line + 60.0, h) * smoothstep(0.5, 0.75, up + small * 0.25 + (streak - 0.5) * 0.4);
	white *= plane < 1.5 ? 0.5 : 0.75;
	// Gullies and steep faces darker, ridges and ledges lighter: the ranges keep their relief through the haze.
	vec3 color = rock * (0.65 + 0.6 * small) * mix(0.75, 1.1, smoothstep(0.3, 0.8, up));
	color = mix(color, forest * (0.8 + 0.4 * big), trees);
	color = mix(color, snow, white);
	// Low cloud: two bands, their edges torn by the noise, thicker on the farther ranges.
	float distance_out = length(world_position.xz);
	float rag = texture(blotches, world_position.xz * 0.0011 + vec2(0.31, 0.67)).g;
	float rag2 = texture(blotches, world_position.xz * 0.004 + vec2(0.71, 0.13)).r;
	float y = world_position.y + (rag - 0.5) * 110.0 + (rag2 - 0.5) * 40.0;
	float cloud = max(band(y, cloud_low, 25.0), band(y, cloud_high, 35.0) * smoothstep(0.35, 0.65, rag2));
	// Only on the mountains' slopes, not on the level land above the fjord's wall near the islands.
	cloud *= smoothstep(350.0, 700.0, distance_out) * (1.0 - smoothstep(0.86, 0.97, up));
	cloud *= cloud_amount * mix(0.55, 1.0, smoothstep(500.0, 1600.0, distance_out));
	// The mist at the foot of a far range: thickest at the water, thinning upward through its lower slopes, torn.
	if (plane > 1.5) {
		float top = plane > 2.5 ? foot_mist.y : foot_mist.x;
		float foot = 1.0 - smoothstep(top * 0.35, top, world_position.y + (rag - 0.5) * top * 0.9 + (rag2 - 0.5) * top * 0.4);
		cloud = max(cloud * 0.6, foot * foot_amount);
	}
	float gloom = clamp(nordic_weather.z, 0.0, 1.0);
	cloud = clamp(cloud * (1.0 + 0.8 * gloom), 0.0, 1.0);
	ALBEDO = color * (1.0 - cloud);
	EMISSION = cloud_color * cloud_energy * cloud;
	ROUGHNESS = mix(0.95, 0.7, white);
	SPECULAR = 0.3 * (1.0 - cloud);
	// Aerial perspective by plane rather than by depth alone.
	float haze = plane < 1.5 ? mix(near_haze.x, near_haze.y, smoothstep(400.0, 1700.0, distance_out))
		: (plane < 2.5 ? far_haze.x : far_haze.y);
	haze = mix(haze, plane < 1.5 ? 0.62 : 0.9, gloom * 0.85);
	FOG = vec4(plane_haze * nordic_sky_dim(), haze);
}
