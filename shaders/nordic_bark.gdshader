shader_type spatial;
// The Nordic forest's wood and stones (scripts/nordic/forest.gd): Scots pine bark (grey-brown and furrowed low on the
// trunk, thin and orange higher up: the models' vertex colour a says how orange), Norway spruce bark, silver-grey dead
// wood, and the ground cover's stones (`project` 1: the granite projected from the world, as the rock is). The bark is
// Poly Haven's pine_bark (CC0, tools/fetch_assets.py) over the models' UVs (about one tile per metre).
// Birch (`birch` 1): the same photograph read only for its pattern: chalk-white bark with dark lenticels drawn out
// round the trunk, black and fissured toward the foot, the thin limbs darker; the models' vertex colour a there is how
// dark the bark is (tools/blender/flora/trees.py birch()).
// The foot of a pine's or a spruce's trunk and its roots (`foot_strength` 1; the models' vertex colour b, 1 at the
// ground, gone a couple of metres up) is a second photograph, Poly Haven's bark_brown_02 (CC0): old, thick, furrowed
// grey bark with moss in its cracks, blended in through the bark's own relief, with moss on the roots' tops and the
// trunk's foot and the darkness of the ground's contact at the very bottom. Both barks carry their ambient occlusion
// and roughness (Poly Haven's ARM maps).
// Vertex colours: r occlusion, g wind weight, b the foot, a orange (birch: dark); the instance's custom data as in
// nordic_needles.gdshader.
render_mode cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_flora.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_texture : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform sampler2D foot_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D foot_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D foot_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 foot_scale = vec2(1.0, 1.0);
uniform float foot_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 foot_tint : source_color = vec3(0.9, 0.88, 0.86);
uniform vec3 moss_color : source_color = vec3(0.27, 0.32, 0.15);
uniform float moss : hint_range(0.0, 1.0) = 0.0;
// How dark the very foot is where it meets the ground (its lowest 0.3 m, model space).
uniform float contact : hint_range(0.0, 1.0) = 0.0;
uniform vec3 tint_low : source_color = vec3(0.62, 0.56, 0.52);
uniform vec3 tint_high : source_color = vec3(0.84, 0.71, 0.62);
// Dead wood and stones: grey, the bark's colour mostly washed out.
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
// A pine's lower bole: the photograph's red washed toward grey where the bark is not orange (vertex alpha 0), the
// grey-brown plated bark of an old Scots pine's lower trunk.
uniform float low_desaturate : hint_range(0.0, 1.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float occlusion_strength : hint_range(0.0, 1.0) = 0.6;
// How much of the crown's occlusion dims the sky's light on the bark (a birch's white bark carries its light into the stand).
uniform float ao_strength : hint_range(0.0, 1.0) = 0.8;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;
// 1: projected from the world (stones), 0: the model's UVs.
uniform float project : hint_range(0.0, 1.0) = 0.0;
uniform float project_scale = 0.6;
// Stones: pale lichen crusts on what faces the sky.
uniform float lichen : hint_range(0.0, 1.0) = 0.0;
uniform float birch : hint_range(0.0, 1.0) = 0.0;
uniform vec3 birch_white : source_color = vec3(0.8, 0.79, 0.75);
uniform vec3 birch_dark : source_color = vec3(0.16, 0.15, 0.14);
// Baking the far trees' impostors (tools/bake_impostors.gd): 1 draws the surface's own colour, 2 its normal in the
// world (0..1, made linear so the 8-bit sRGB picture stores it as is), 3 white (its coverage), as emission under no light.
uniform int capture = 0;

varying float v_occlusion;
varying float v_orange;
varying float v_foot;
varying float v_variation;
varying vec3 v_world;
varying vec3 v_world_normal;
// This level's cross-fade (flora_cross), and where on the model a pixel is (its noise is fixed there, the same for
// every level of the instance, so two levels cross-fading share their pixels out between them).
varying flat vec2 v_cross;
varying vec3 v_model;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float d = flora_distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	v_cross = flora_cross(d, INSTANCE_CUSTOM);
	float grow = flora_grow(d, INSTANCE_CUSTOM);
	v_model = VERTEX;
	v_occlusion = COLOR.r;
	v_orange = COLOR.a;
	// (Godot reads the models' vertex colours as sRGB and linearises them: undone, roughly.)
	v_foot = sqrt(COLOR.b) * foot_strength;
	v_variation = INSTANCE_CUSTOM.x;
	VERTEX = flora_limb(VERTEX, CUSTOM0, origin, mat3(MODEL_MATRIX), nordic_time);
	VERTEX += flora_wind(VERTEX, COLOR.g, origin, nordic_time);
	VERTEX *= grow * flora_drawn(v_cross, grow);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	if (v_cross.x < 1.0 || v_cross.y > 0.0) {
		if (!flora_shows(v_cross, flora_noise(floor(v_model * 40.0) + v_variation * 1013.0))) {
			discard;
		}
	}
	vec3 base;
	if (project > 0.5) {
		vec3 w = pow(abs(v_world_normal), vec3(4.0));
		w /= w.x + w.y + w.z;
		vec3 p = v_world * project_scale;
		base = texture(albedo_texture, p.zy).rgb * w.x + texture(albedo_texture, p.xz).rgb * w.y + texture(albedo_texture, p.xy).rgb * w.z;
		float crust = smoothstep(0.45, 0.9, v_world_normal.y) * smoothstep(0.35, 0.6, texture(albedo_texture, p.xz * 0.37).g);
		base = mix(base, vec3(0.62, 0.64, 0.56), crust * lichen);
	} else {
		base = texture(albedo_texture, UV * uv_scale).rgb;
		NORMAL_MAP = texture(normal_texture, UV * uv_scale).xyz;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	vec3 arm = project > 0.5 ? vec3(1.0, roughness_value, 0.0) : texture(arm_texture, UV * uv_scale).rgb;
	float rough = arm.g;
	float cavity = arm.r;
	float foot = 0.0;
	if (v_foot > 0.001) {
		vec2 fuv = UV * foot_scale;
		vec3 fa = texture(foot_albedo, fuv).rgb * foot_tint;
		vec3 farm = texture(foot_arm, fuv).rgb;
		// Through the relief: the old bark's ridges reach up first, its furrows last.
		foot = smoothstep(0.15, 0.75, v_foot + (farm.r - 0.6) * 0.7);
		base = mix(base, fa, foot);
		NORMAL_MAP = mix(NORMAL_MAP, texture(foot_normal, fuv).xyz, foot);
		rough = mix(rough, farm.g, foot);
		cavity = mix(cavity, farm.r, foot);
	}
	float grey = dot(base, vec3(0.299, 0.587, 0.114));
	base = mix(base, vec3(grey), clamp(desaturate + low_desaturate * (1.0 - v_orange), 0.0, 1.0));
	vec3 color = base * mix(mix(tint_low, tint_high, v_orange), vec3(1.0), foot) * mix(0.85, 1.12, v_variation);
	if (birch > 0.5) {
		// The photograph stretched along the trunk gives marks drawn out round it: the lenticels.
		float streak = dot(texture(albedo_texture, vec2(UV.x * 0.6, UV.y * 5.0 + 0.37)).rgb, vec3(0.333));
		float lenticel = 1.0 - smoothstep(0.12, 0.24, streak);
		vec3 white = birch_white * mix(0.82, 1.04, smoothstep(0.1, 0.5, grey)) * mix(0.94, 1.04, v_variation);
		white = mix(white, birch_dark * 1.6, lenticel * 0.85);
		// Toward the foot (and on the thin limbs) dark: the photograph's furrows black, its plates still pale grey.
		vec3 fissured = mix(birch_dark, birch_white * 0.55, smoothstep(0.25, 0.55, grey));
		color = mix(white, fissured, smoothstep(0.15, 0.85, v_orange));
		if (project < 0.5) {
			NORMAL_MAP_DEPTH = normal_strength * mix(0.25, 1.0, v_orange);
		}
	}
	if (v_foot > 0.001 && moss > 0.0) {
		// Moss low on the trunk and over the roots: on what faces up and away from the south-westerly's rain shadow,
		// in the bark's hollows first, in patches.
		float facing = clamp(v_world_normal.y * 0.8 + dot(v_world_normal.xz, vec2(0.0, -0.6)) + 0.35, 0.0, 1.0);
		float patch = smoothstep(0.35, 0.7, texture(albedo_texture, UV * uv_scale * 0.21 + vec2(0.31, 0.17)).g * 2.2);
		float m = moss * smoothstep(0.25, 0.85, v_foot) * facing * mix(0.35, 1.0, patch) * smoothstep(0.25, 0.75, 1.0 - cavity * 0.6);
		color = mix(color, moss_color * mix(0.7, 1.1, grey * 2.0), clamp(m, 0.0, 1.0));
		rough = mix(rough, 0.95, m);
	}
	if (contact > 0.0) {
		color *= mix(1.0 - contact, 1.0, smoothstep(-0.05, 0.35, v_model.y));
	}
	ALBEDO = color * mix(1.0, v_occlusion, occlusion_strength) * mix(1.0, cavity, 0.5);
	AO = mix(1.0, v_occlusion, ao_strength) * cavity;
	ROUGHNESS = project > 0.5 ? roughness_value : clamp(rough * roughness_value / 0.9, 0.0, 1.0);
	SPECULAR = 0.3;
	if (capture == 1) {
		EMISSION = ALBEDO;
		ALBEDO = vec3(0.0);
	} else if (capture == 3) {
		EMISSION = vec3(1.0);
		ALBEDO = vec3(0.0);
	} else if (capture == 2) {
		vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz) * 0.5 + 0.5;
		EMISSION = mix(n / 12.92, pow((n + 0.055) / 1.055, vec3(2.4)), step(0.04045, n));
		ALBEDO = vec3(0.0);
	}
}
