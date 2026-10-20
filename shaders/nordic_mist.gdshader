shader_type spatial;
// The Nordic world's mist and low cloud (scripts/nordic/mist.gd): banks lying on the fjord and round the far islands,
// cloud wrapped round the mountains' flanks and lying on the cliff's top (02, 03, 04, 06). Each is a soft sheet: a
// level one (seen from above, it fades as you look along it) or an upright bank that turns about Y to face the camera
// (seen from the side, it fades as you look down on it), so a bank of both reads as a volume from any angle. Where a
// sheet meets land or water it fades over `softness` metres (the depth buffer), near the camera it fades out, and its
// shape is a slow drifting noise. Unshaded: the light (scripts/nordic/light.gd) sets its colours for each mood; the
// distance fog still lies over it, as over everything else.
// Vertex data: UV the sheet's own 0..1 extent; UV2 an upright bank's corner offset (m) from its centre (VERTEX);
// COLOR r 1 for an upright bank, g a per-sheet random number, b how much less of `softness` it takes (0 all of it; the
// cliff's strips, lying close to the rock, take a quarter), a its opacity.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/nordic_wind.gdshaderinc"

uniform sampler2D noise_texture : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
uniform vec3 mist_color : source_color = vec3(0.62, 0.66, 0.70);
// The colour in a bank's denser, shaded middle (the underside of a cloud).
uniform vec3 mist_shade : source_color = vec3(0.48, 0.52, 0.57);
// How lit a bank's foot is, from `mist_shade` (0) to `mist_color` (1): its top is fully lit (1 keeps one colour).
uniform float mist_lift : hint_range(0.0, 1.0) = 1.0;
uniform float density : hint_range(0.0, 1.0) = 0.55;
uniform float softness = 18.0;
uniform float near_fade = 40.0;
uniform float noise_scale = 0.0035;
uniform float drift = 0.0012;

varying float v_upright;
varying float v_seed;
varying float v_opacity;
varying float v_soft;
varying vec3 v_world;

void vertex() {
	v_upright = COLOR.r;
	v_seed = COLOR.g;
	v_opacity = COLOR.a;
	v_soft = max(1.0 - COLOR.b, 0.05);
	if (COLOR.r > 0.5) {
		// Turn about Y to face the camera.
		vec3 to_camera = CAMERA_POSITION_WORLD - VERTEX;
		vec3 right = normalize(vec3(to_camera.z, 0.0, -to_camera.x) + vec3(0.0001, 0.0, 0.0));
		VERTEX += right * UV2.x + vec3(0.0, UV2.y, 0.0);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 view_dir = normalize(v_world - CAMERA_POSITION_WORLD);
	// The sheet's shape: a drifting two-octave noise, eaten away toward the edges (so they break up like cloud rather
	// than fade evenly), in the sheet's own metres (UV2 across an upright bank, the ground's x and z under a level one).
	// An upright bank is a band: long and soft along, densest a little above its foot and thinning upward, its noise
	// drawn out sideways, so banks read as layers of low cloud lying across the land (02, 03) rather than as puffs.
	vec2 centred = UV * 2.0 - 1.0;
	float edge;
	if (v_upright > 0.5) {
		float rise = 1.0 - UV.y;
		edge = (1.0 - smoothstep(0.3, 1.0, abs(centred.x))) * smoothstep(0.0, 0.3, rise) * (1.0 - smoothstep(0.35, 1.0, rise));
	} else {
		edge = 1.0 - smoothstep(0.2, 1.0, length(centred));
	}
	vec2 p = (v_upright > 0.5 ? UV2 * vec2(0.45, 2.0) : v_world.xz) * noise_scale;
	// The cliff's strips (less softness) are small: a finer noise tears them into wisps rather than smooth bands.
	p *= v_soft < 0.99 ? 4.0 : 1.0;
	// Drifting downwind with the world's one wind (nordic_wind.gdshaderinc): a level sheet along it, an upright bank
	// sideways across its face, the way the wind crosses it.
	vec2 downwind = v_upright > 0.5 ? vec2(sign(NORDIC_WIND.x), 0.0) : NORDIC_WIND;
	p += vec2(v_seed * 17.0, v_seed * 31.0) - nordic_time * drift * downwind;
	float n = texture(noise_texture, p).r * 0.6 + texture(noise_texture, p * 2.7 + 0.37).g * 0.4;
	float shape = smoothstep(0.22, 0.78, n - (1.0 - edge) * 0.45) * smoothstep(0.0, 0.3, edge);
	// Seen along a level sheet, or from above an upright bank, it thins away rather than showing its edge.
	float facing = v_upright > 0.5 ? 1.0 - smoothstep(0.25, 0.75, abs(view_dir.y)) : smoothstep(0.03, 0.35, abs(view_dir.y));
	// Where it meets land or water.
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float behind = (-scene.z / scene.w) - (-VERTEX.z);
	float soft = clamp(behind / (softness * v_soft), 0.0, 1.0);
	float near = smoothstep(near_fade * 0.5, near_fade, -VERTEX.z);
	// Lit from above, as the overcast lights everything else (research/light_atmosphere.md action 18): an upright
	// bank's top in `mist_color`, its foot toward `mist_shade` (`mist_lift` of the way up from it), a level sheet seen
	// from below its shaded underside; the denser middle of the noise shaded as before.
	float lit = v_upright > 0.5 ? smoothstep(0.05, 0.85, 1.0 - UV.y) : (view_dir.y > 0.0 ? 0.0 : 1.0);
	lit = mix(mist_lift, 1.0, lit) * (1.0 - smoothstep(0.55, 0.9, n) * 0.4);
	ALBEDO = mix(mist_shade, mist_color, lit);
	ALPHA = clamp(density * v_opacity * shape * facing * soft * near, 0.0, 1.0);
}
