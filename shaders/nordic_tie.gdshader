shader_type spatial;
// A form-tie hole in the board-formed concrete (materials.json's nordic_tie; LOOK_PLAYBOOK action 16): the kit lays a
// small disc a hair proud of the wall with UVs round its centre (tools/blender/nordic_kit.py ties()), and this draws
// it as a cone recessed into the wall: its sloping sides take the light as a hollow does (lit low, shaded high under
// an overcast), and the dark plug at its bottom slides with the view by its depth, so the hole reads as a hole from
// any angle rather than a painted dot. The rim is the concrete's own colour and macro tint (nordic_concrete.gdshaderinc).
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_concrete.gdshaderinc"

uniform vec3 concrete_color : source_color = vec3(0.44, 0.46, 0.48);
uniform vec3 plug_color : source_color = vec3(0.07, 0.07, 0.065);
uniform sampler2D blotches : filter_linear_mipmap, repeat_enable;
// How deep the cone is, a share of its radius, and how far down the sides slope.
uniform float depth = 0.9;
uniform float plug = 0.42;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// The disc's own frame from the screen's derivatives (a cotangent frame: no tangents in the model).
	vec3 dp1 = dFdx(VERTEX);
	vec3 dp2 = dFdy(VERTEX);
	vec2 duv1 = dFdx(UV);
	vec2 duv2 = dFdy(UV);
	vec3 n = normalize(NORMAL);
	vec3 dp2perp = cross(dp2, n);
	vec3 dp1perp = cross(n, dp1);
	vec3 t = dp2perp * duv1.x + dp1perp * duv2.x;
	vec3 b = dp2perp * duv1.y + dp1perp * duv2.y;
	float inv = inversesqrt(max(dot(t, t), dot(b, b)));
	t *= inv;
	b *= inv;
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	// The plug at the bottom, seen through the cone's mouth: shifted against the view by the cone's depth.
	vec3 eye = vec3(dot(VIEW, t), dot(VIEW, b), max(dot(VIEW, n), 0.2));
	vec2 bottom = q - eye.xy / eye.z * depth * 0.5;
	float in_plug = 1.0 - smoothstep(plug - 0.06, plug + 0.04, length(bottom));
	// The cone's side: its normal leans in toward the axis.
	vec2 outward = r > 1e-3 ? q / r : vec2(0.0);
	vec3 side = normalize(t * -outward.x * 0.8 + b * -outward.y * 0.8 + n * 0.6);
	float on_side = smoothstep(0.0, 0.2, r) * (1.0 - in_plug);
	NORMAL = normalize(mix(n, side, on_side * (1.0 - smoothstep(0.92, 1.0, r))));
	vec3 rim = concrete_color * concrete_macro(blotches, world_pos, world_normal);
	// Deeper is darker: the cone's sides fall into the hole's own shade toward the plug.
	float shade = mix(1.0, 0.45, (1.0 - smoothstep(plug, 1.0, r)) * on_side);
	ALBEDO = mix(rim * shade, plug_color, in_plug);
	ROUGHNESS = mix(0.92, 0.7, in_plug);
	AO = mix(1.0, 0.35, in_plug + (1.0 - r) * 0.4);
	AO_LIGHT_AFFECT = 0.4;
}
