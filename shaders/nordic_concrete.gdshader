shader_type spatial;
// The pavilions' board-formed concrete (materials.json's nordic_concrete; LOOK_PLAYBOOK action 20): the photograph
// (albedo x tint, normal map, ARM) as ORMMaterial3D drew it, with what makes a wall read as poured in place rather
// than built of 1.8 m blocks from afar, the photograph's tile repeating on a grid:
//  * pours: each lift (LIFT high, in the building's frame, from its floor) of each wall is a pour of its own, a little
//    lighter or darker, greener or browner than the next, its formwork boards shifted along so no tile lines up with
//    the one over it (nordic_concrete.gdshaderinc concrete_pour());
//  * lift lines: where one pour met the next, a thin dark joint with a ragged bleed of paste under it, faded out
//    once it is thinner than a pixel so it never shimmers;
//  * a world-space macro tint in large soft blotches (concrete_macro());
//  * rain streaks down the faces the rain reaches (scripts/nordic/rain_map.gd: nothing over them close in front),
//    darker in narrow runs from the wall's top, each its own length; the faces under a roof's overhang and every
//    wall indoors stay clean.
// The drips under sills, the damp at the footings and the stains are decals (scripts/nordic/decals.gd).
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_concrete.gdshaderinc"

uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_texture : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float roughness = 1.0;
uniform vec3 uv_scale = vec3(1.0);
uniform sampler2D blotches : filter_linear_mipmap, repeat_enable;
// One day's pour (m), and how much the pours differ in tone (a share of the colour) and hue.
uniform float lift = 1.2;
uniform float pour_tone = 0.14;
uniform float pour_hue = 0.035;
// The lift line's darkness, and the streaks'.
uniform float joint_dark = 0.32;
uniform float streak_dark = 0.22;
// As the wet surfaces' (shaders/nordic_wet.gdshader): r the highest surface over each cell (height / 100).
uniform sampler2D rain_map : filter_linear, repeat_disable;
uniform vec4 rain_rect = vec4(0.0);

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	local_pos = VERTEX;
	local_normal = NORMAL;
	UV = UV * uv_scale.xy;
}

float shelter_top(vec2 p) {
	vec2 uv = (p - rain_rect.xy) / rain_rect.zw;
	if (rain_rect.z <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return -1000.0;
	}
	return texture(rain_map, uv).r * 100.0;
}

void fragment() {
	bool upright = abs(local_normal.y) < 0.6;
	vec3 pour = concrete_pour(local_pos, local_normal, lift);
	vec2 uv = UV;
	if (upright) {
		// The kit lays a wall's boards level (u up the wall, v along it: tools/blender/nordic_kit.py _uv()): each pour's
		// formwork shifted along by its own share of a tile.
		uv.y += pour.z * 0.83;
	}
	vec4 albedo = texture(albedo_texture, uv) * albedo_tint;
	vec3 arm = texture(arm_texture, uv).rgb;
	vec3 colour = albedo.rgb * concrete_macro(blotches, world_pos, world_normal);
	if (upright) {
		colour *= 1.0 + (pour.x - 0.5) * pour_tone * 2.0;
		colour *= mix(vec3(1.0 - pour_hue, 1.0, 1.0 - pour_hue * 0.6), vec3(1.0 + pour_hue * 0.5, 1.0, 1.0 - pour_hue), pour.y);
		// The lift line: thin, dark, broken; faded out as it falls under a pixel (its share of the pixel kept as tone).
		float level = local_pos.y / lift;
		float from_joint = abs(fract(level + 0.5) - 0.5) * lift;
		float pixel = max(fwidth(local_pos.y), 1e-4);
		float width = 0.007;
		float joint = (1.0 - smoothstep(width, width + pixel * 1.5, from_joint)) * clamp(width * 2.0 / pixel, 0.0, 1.0);
		vec2 along = abs(local_normal.x) > abs(local_normal.z) ? local_pos.zy : local_pos.xy;
		float broken = texture(blotches, vec2(along.x / 2.3, level * 0.37)).g;
		joint *= smoothstep(0.25, 0.55, broken);
		// The bleed: grout that ran out of the joint below it, a few centimetres, ragged.
		float under = fract(level) * lift;
		float bleed = (1.0 - smoothstep(0.0, 0.03 + 0.07 * broken, lift - under)) * smoothstep(0.35, 0.6, texture(blotches, vec2(along.x / 0.9, level)).r);
		colour *= 1.0 - joint * joint_dark - bleed * 0.06;
		arm.g = mix(arm.g, arm.g * 0.85, bleed);
		// Rain streaks where the face is open to the rain: nothing stands over the air just before it.
		if (rain_rect.z > 0.0) {
			vec2 before = world_pos.xz + normalize(world_normal.xz + vec2(1e-4)) * 0.4;
			float exposed = 1.0 - smoothstep(0.2, 0.8, shelter_top(before) - world_pos.y);
			// Down from the wall's top (the roof over the air just behind the face), each run its own length.
			float below_top = shelter_top(world_pos.xz - normalize(world_normal.xz + vec2(1e-4)) * 0.4) - world_pos.y;
			vec2 run = abs(world_normal.x) > abs(world_normal.z) ? world_pos.zy : world_pos.xy;
			float column = texture(blotches, vec2(run.x / 1.3, 0.37)).g;
			float length_down = 0.8 + 3.5 * texture(blotches, vec2(run.x / 0.61, 0.71)).r;
			float streak = column * 0.6 + texture(blotches, vec2(run.x / 0.37, run.y / 6.0)).r * 0.4;
			float from_top = 1.0 - smoothstep(length_down * 0.4, length_down, below_top);
			colour *= 1.0 - exposed * from_top * streak_dark * smoothstep(0.5, 0.78, streak);
		}
	}
	ALBEDO = colour;
	ROUGHNESS = arm.g * roughness;
	AO = arm.r;
	AO_LIGHT_AFFECT = 0.0;
	NORMAL_MAP = texture(normal_texture, uv).rgb;
}
