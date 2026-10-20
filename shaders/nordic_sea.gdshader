shader_type spatial;
// The Nordic world's sea (scripts/nordic/sea.gd): clear, dark teal water that mirrors the islands, the cliff, the lit
// windows and a bright overcast sky, with soft ripples, the rock seen through it where it is shallow (teal-green over
// pale granite, darkening to slate as it deepens), and foam where it meets rock and under the waterfall. Lit by hand
// (unshaded): the reflection is traced through the screen against what is already drawn (islands, buildings, lamps),
// softened and drawn out into vertical streaks as calm water draws them, and where that finds nothing it is the sky's
// own panorama, tinted as the sky shader tints it, so the water never shows a reflection that isn't there. Fog still
// applies.
// Docs: docs/reference/nordic/round2/09_materials.jpg ("dark fjord water"), 02 for the shallows from above, 03, 04 and
// 06 for the reflections.
render_mode blend_mix, depth_draw_always, cull_back, unshaded, shadows_disabled;

// The sky's drifting low cloud (as the sky draws it), mirrored from the water's own point.
#include "res://shaders/nordic_clouds.gdshaderinc"
// The world's one wind: its gusts darken and roughen the water in cat's-paws as they cross it.
#include "res://shaders/nordic_wind.gdshaderinc"

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
// Two seamless ripple normal maps (scripts/nordic/sea.gd) and the sky's panorama.
uniform sampler2D ripples_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripples_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
// A seamless foam noise (scripts/nordic/sea.gd): the shore's lace and the plunge pool's churn.
uniform sampler2D foam_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float panorama_amount = 1.0;
uniform float panorama_turn = 0.0;
uniform vec3 sky_tint : source_color = vec3(1.0);
uniform float sky_energy = 1.0;
uniform float panorama_saturation = 1.0;
// As the sky shader's (scripts/nordic/light.gd sets both alike).
uniform float sky_contrast = 1.0;
uniform float sky_mid = 1.0;
uniform float zenith_shade = 1.0;
uniform vec3 sky_fallback : source_color = vec3(0.62, 0.66, 0.70);
uniform vec3 haze_color : source_color = vec3(0.60, 0.64, 0.68);
uniform float haze_amount = 0.6;
uniform float haze_height = 0.12;
uniform vec3 cloud_tone : source_color = vec3(0.6, 0.64, 0.7);
uniform float cloud_shade = 0.7;
uniform float cloud_amount = 0.0;

// The light the water itself sends back (scattered in it), over deep water and over the shallows (scripts/nordic/
// light.gd sets them for each light): slate teal in the deep, teal-green where the bottom is near.
uniform vec3 deep_color : source_color = vec3(0.07, 0.15, 0.17);
uniform vec3 shallow_color : source_color = vec3(0.09, 0.19, 0.19);
// How quickly light dies in the water (per metre of the view's path through it): red first, so the rock below turns
// teal-green and then fades into the deep colour.
uniform vec3 absorption = vec3(0.56, 0.21, 0.29);
// How much of the path's light is the water's own colour rather than the bottom's (per metre).
uniform float scattering = 0.26;
// Over this path (m) the scattered colour goes from the shallows' to the deep's.
uniform float shallow_depth = 7.0;
uniform vec3 foam_color : source_color = vec3(0.78, 0.80, 0.80);
uniform float foam_width = 0.45;
// Where the swell comes from (the open sea in the east, a little south): foam breaks on the shores that face it and
// hardly at all in the lee, and even there only in broken stretches.
uniform vec2 swell_from = vec2(0.93, 0.37);
uniform float foam_amount = 0.75;
// Swell (ripples_a and b: long, low and slow) and wavelets (ripples_b again, small, near the eye only).
uniform float ripple_strength = 0.12;
uniform float ripple_scale = 0.045;
uniform float wavelet_strength = 0.04;
uniform float wavelet_scale = 0.55;
uniform vec2 drift = vec2(0.012, 0.006);
// Cat's-paws (LOOK_PLAYBOOK action 11): where a gust of the world's one wind (nordic_wind.gdshaderinc, the gusts the
// trees and the heath sway in) touches the water, patches of it are ruffled: rougher (`catspaw_ripple`, the share its
// ripples steepen by) and darker (`catspaw_dark`, the share of the mirror they break), sweeping downwind with the gust over the
// calm water round them. `catspaw` is how much (the light's).
uniform float catspaw = 1.0;
uniform float catspaw_ripple = 0.7;
uniform float catspaw_dark = 0.45;
uniform vec3 sun_direction = vec3(0.3, 0.4, -0.8);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.88);
uniform float sun_glint = 0.6;
uniform float reflection_strength = 1.0;
// Seen from the air, wind-roughened water mirrors more of the bright sky toward the horizon than a calm surface's
// Fresnel gives (research/light_atmosphere.md action 19: the overview's flat teal against the references' water
// silvering into the distance): at most this much more of the reflection, growing as the view grazes the water, from
// an eye `sheen_height` (least, most) metres up.
uniform float horizon_sheen = 0.0;
uniform vec2 sheen_height = vec2(12.0, 50.0);
// How soft what the water mirrors is (a mip level of the screen), and how far (in screen heights, per unit of slope)
// it is drawn out into vertical streaks.
uniform float reflection_blur = 1.4;
uniform float reflection_streak = 0.09;
// The fjord's cliff in the reflection where the trace through the screen can't find it (art_direction.md action 7 of
// batch 2: at a frame's edge the traced ray leaves the screen and fell back to the bright sky low over the horizon, a
// pale slab of water brighter than the windows at dusk, where the cliff stands in the way): a wall at x = cliff_x
// (scripts/nordic/sea.gd: about the slope's middle) up to cliff_height along the fjord (|z| < cliff_reach), its rock
// a shade of the haze, hazier with distance. cliff_height 0 turns it off.
uniform float cliff_x = -110.0;
uniform float cliff_height = 0.0;
uniform float cliff_reach = 600.0;
uniform float cliff_shade = 0.3;
// How many steps the reflection's march takes (scripts/nordic/light.gd sets it for each quality preset).
uniform int reflection_steps = 28;
// Where the waterfall meets the sea (scripts/nordic/falls.gd's landing): the plunge pool, churned white round it.
uniform vec3 falls_foot = vec3(-97.5, 0.0, 15.0);
uniform float falls_radius = 11.0;
// Which way the pool drains (out into the channel, east): the falls' foam is carried that way, further than back
// toward the wall.
uniform vec2 falls_downstream = vec2(0.96, 0.28);
// Where things cut the water (scripts/nordic/waterline.gd): a top-down map over contact_area (x, z, width, depth) of
// how far each cell is from the nearest pile, post, hull or rock at the waterline (0..1 of contact_range metres; r what
// is always there, g the grant pieces, shown as grant_contact says). A thin foam ring hugs each, broken and breathing
// with the swell, and the water round it is a little darker (shade and the wet surface).
uniform sampler2D contact_map : hint_default_white, filter_linear, repeat_disable;
uniform vec4 contact_area = vec4(0.0, 0.0, 0.0, 0.0);
uniform float contact_range = 0.8;
uniform float grant_contact = 1.0;
uniform float contact_foam = 0.8;
// How the water runs in the falls' pool (scripts/nordic/pool_flow.gd), over pool_area (x, z, width, depth): r which
// streamline (the angle it left the plunge at), g its age (seconds since it left), b its speed (m/s), a 1 + how much old
// foam gathers there (0 on land). The falls' foam is drawn in coordinates that move with the water: across the
// streamlines (`pool_across` per radian) and along them (`pool_along` per second of age), so it is carried round the
// boulders and out of the channel's ends at the water's own pace, streaked where it runs fast, bunched where it slows,
// thinning with age (`pool_fade` seconds), and old foam lies in rafts in the dead water and against the shore.
uniform sampler2D pool_flow : hint_default_black, filter_linear, repeat_disable;
uniform vec4 pool_area = vec4(0.0);
uniform float pool_across = 0.75;
uniform float pool_along = 0.08;
uniform float pool_fade = 22.0;

// Foam carried out from the plunge and on downstream (two phases of a flow, crossfaded, so it never stretches), drawn
// out along the way it flows into streaks and torn sheets: x the streaks, y a finer lace.
vec2 plunge_foam(vec2 xz, vec2 centre) {
	vec2 rel = xz - centre;
	vec2 dir = normalize(rel / max(length(rel), 0.5) + falls_downstream * 0.9);
	vec2 side = vec2(-dir.y, dir.x);
	// In the flow's own frame: long along it, narrow across it.
	vec2 frame = vec2(dot(rel, dir) * 0.07, dot(rel, side) * 0.28);
	vec2 fine = vec2(dot(rel, dir) * 0.24, dot(rel, side) * 0.75);
	float cycle = TIME * 0.12;
	float p0 = fract(cycle);
	float p1 = fract(cycle + 0.5);
	float w = abs(p0 * 2.0 - 1.0);
	float a = texture(foam_noise, frame - vec2(p0 * 0.5, 0.0)).r;
	float b = texture(foam_noise, frame - vec2(p1 * 0.5, 0.0) + vec2(0.37, 0.71)).r;
	float c = texture(foam_noise, fine - vec2(p0 * 1.2, 0.0) + vec2(0.13, 0.29)).r;
	float d = texture(foam_noise, fine - vec2(p1 * 1.2, 0.0) + vec2(0.61, 0.43)).r;
	return vec2(mix(a, b, w), mix(c, d, w));
}

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// The sky seen from `origin` along `direction`, as the sky shader draws it, its low cloud too.
vec3 sky(vec3 direction, vec3 origin) {
	vec3 d = normalize(direction);
	d.y = max(d.y, 0.02);
	d = normalize(d);
	float u = atan(d.x, -d.z) / (2.0 * PI) + 0.5 + panorama_turn;
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	vec3 photo = texture(panorama, vec2(u, v)).rgb;
	photo = mix(vec3(dot(photo, vec3(0.2126, 0.7152, 0.0722))), photo, panorama_saturation);
	float photo_lum = max(dot(photo, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
	// The weather's gloom, as the sky shader draws it (flatter, hazier, more scud) and as dark (nordic_sky_dim()).
	float gloom = clamp(nordic_weather.z, 0.0, 1.0);
	photo *= pow(photo_lum / sky_mid, mix(sky_contrast, 0.55, gloom) - 1.0);
	vec3 color = mix(sky_fallback, photo, panorama_amount) * sky_tint * sky_energy;
	color *= mix(1.0, zenith_shade, smoothstep(0.04, 0.8, d.y));
	if (cloud_amount > 0.0) {
		color = nordic_cloud_over(color, nordic_cloud_ray(origin, d), min(cloud_amount * (1.0 + 0.6 * gloom), 1.0), cloud_tone, cloud_shade, sky_energy);
	}
	float haze = (1.0 - smoothstep(0.0, haze_height * (1.0 + 2.5 * gloom), d.y)) * mix(haze_amount, 0.85, gloom);
	return mix(color, haze_color * sky_energy, clamp(haze, 0.0, 1.0)) * nordic_sky_dim();
}

float linear_depth(vec2 uv, mat4 inv_projection) {
	float depth = texture(depth_texture, uv).r;
	vec4 view = inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return view.z / view.w;
}

// The point drawn at `uv`, in view space.
vec3 view_point(vec2 uv, mat4 inv_projection) {
	float depth = texture(depth_texture, uv).r;
	vec4 view = inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return view.xyz / view.w;
}

void fragment() {
	vec3 p = world_position;
	float distance_to_eye = length(VERTEX);
	// Swell everywhere (so the far water is never a flat mirror), wavelets only near (beyond, their mipmaps flatten).
	float fade = 1.0 - smoothstep(40.0, 320.0, distance_to_eye);
	float near = 1.0 - smoothstep(6.0, 70.0, distance_to_eye);
	vec2 uv_a = p.xz * ripple_scale + drift * TIME;
	vec2 uv_b = p.xz * ripple_scale * 2.9 + vec2(-drift.y, drift.x) * TIME * 1.7;
	vec3 na = texture(ripples_a, uv_a).xyz * 2.0 - 1.0;
	vec3 nb = texture(ripples_b, uv_b).xyz * 2.0 - 1.0;
	vec2 slope = (na.xy * 0.6 + nb.xy * 0.4) * ripple_strength * (0.35 + 0.65 * fade);
	// Cat's-paws: the gust there, broken into patches some tens of metres across that travel with it.
	float paw = 0.0;
	if (catspaw > 0.0) {
		float gust = nordic_gust(p.xz, nordic_time);
		vec2 moving = p.xz - NORDIC_WIND * NORDIC_GUST_SPEED * nordic_time;
		float patches = texture(foam_noise, moving * 0.0045 + vec2(0.41, 0.07)).r * 0.65
			+ texture(foam_noise, moving * 0.013 + vec2(0.23, 0.81)).r * 0.35;
		paw = smoothstep(0.5, 0.8, gust * 0.6 + patches * 0.6) * catspaw;
	}
	// Ruffled: the water's own ripples steepened under the gust (no new, quicker ripples: those shimmer from frame to
	// frame); the darkening below carries the patch where they are too small to see.
	slope *= 1.0 + catspaw_ripple * paw;
	if (near > 0.0) {
		vec3 nw = texture(ripples_b, p.xz * wavelet_scale + vec2(drift.x * 2.3, -drift.y * 1.4) * TIME * 3.0).xyz * 2.0 - 1.0;
		slope += nw.xy * wavelet_strength * near;
	}
	// Rain: rings spreading from the drops near the eye (nordic_weather.gdshaderinc), and further off the water's
	// mirror softened, as a shower dulls it.
	float raining = nordic_weather.x;
	float pixel = length(fwidth(p.xz));
	if (raining > 0.001 && near > 0.0) {
		slope += nordic_rain_ripples(p.xz, nordic_time, raining, 0.55, pixel) * 0.07 * near;
	}
	// Churn under the falls: choppy, breaking water.
	float falls_distance = length(p.xz - falls_foot.xz);
	float near_falls = 1.0 - smoothstep(0.0, falls_radius, falls_distance);
	// The foam reaches further downstream than back toward the wall.
	vec2 falls_rel = p.xz - falls_foot.xz;
	float falls_along = dot(falls_rel, falls_downstream);
	float falls_reach = length(vec2(falls_along / (falls_along > 0.0 ? 2.0 : 1.0),
		dot(falls_rel, vec2(-falls_downstream.y, falls_downstream.x)) / 1.15));
	float foam_falls = 1.0 - smoothstep(falls_radius * 0.2, falls_radius * 1.05, falls_reach);
	if (near_falls > 0.0) {
		vec3 nc = texture(ripples_b, p.xz * 0.35 + vec2(TIME * 0.21, -TIME * 0.17)).xyz * 2.0 - 1.0;
		slope += (nb.xy - na.yx + nc.xy * 1.5) * near_falls * 0.6;
	}
	// How far the nearest thing cutting the water is (metres; contact_range or more where nothing is near).
	float contact = contact_range;
	if (contact_area.z > 0.0) {
		vec2 cuv = (p.xz - contact_area.xy) / contact_area.zw;
		if (cuv.x > 0.0 && cuv.y > 0.0 && cuv.x < 1.0 && cuv.y < 1.0) {
			vec2 c = texture(contact_map, cuv).rg;
			contact = min(c.r, mix(1.0, c.g, grant_contact)) * contact_range;
		}
	}
	// Soft and uneven (the water's own ripples move its edge), never a ruled band.
	float near_contact = 1.0 - smoothstep(0.0, 0.18 + 0.32 * (nb.x * 0.5 + 0.5), contact);
	vec3 n_world = normalize(vec3(slope.x, 1.0, slope.y));
	vec3 n_view = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	vec3 view_dir = normalize(VERTEX);

	// What lies under the water, and how far through the water it is.
	float surface_z = VERTEX.z;
	float scene_z = linear_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	float thickness = max(surface_z - scene_z, 0.0);
	vec2 refract_uv = SCREEN_UV + slope * 0.06 * clamp(thickness, 0.0, 3.0) / max(1.0, distance_to_eye * 0.05);
	// Don't pull in what stands in front of the water.
	float refract_z = linear_depth(refract_uv, INV_PROJECTION_MATRIX);
	if (refract_z > surface_z) {
		refract_uv = SCREEN_UV;
		refract_z = scene_z;
	}
	float path = max(surface_z - refract_z, 0.0);
	// How deep the bottom lies: the light that lit it came down through that much water (the rock is drawn as if dry).
	vec3 bottom = (INV_VIEW_MATRIX * vec4(view_point(refract_uv, INV_PROJECTION_MATRIX), 1.0)).xyz;
	float depth_below = clamp(p.y - bottom.y, 0.0, 30.0);
	// The bottom, seen through the water: red goes first, so pale rock turns teal-green and then fades.
	vec3 seen = textureLod(screen_texture, refract_uv, 0.0).rgb;
	// Clearer and murkier water in broad patches, so the shallows round an island fade unevenly.
	float clarity = mix(0.55, 1.0, smoothstep(0.3, 0.7, texture(foam_noise, p.xz * 0.018 + vec2(0.23, 0.59)).r));
	vec3 transmitted = seen * exp(-absorption * (path + depth_below) / clarity);
	// The water's own colour over it: the shallows' teal-green near the bottom, slate teal in the deep.
	float body = 1.0 - exp(-scattering * path);
	vec3 scattered = mix(shallow_color, deep_color, smoothstep(0.5, shallow_depth, path)) * nordic_sky_dim();
	vec3 water = mix(transmitted, scattered, body);
	// Darker round a post or a hull: its shade on the water and the water's own wet film against it.
	water *= 1.0 - 0.3 * near_contact * near_contact;
	// The plunge pool: aerated water, pale green-white, over all of it.
	water = mix(water, vec3(0.30, 0.38, 0.36) * sky_energy, near_falls * near_falls * 0.6);

	// Reflection: traced through the depth buffer along the mirrored ray; the sky's panorama where it escapes.
	vec3 r_view = reflect(view_dir, n_view);
	vec3 r_world = normalize((INV_VIEW_MATRIX * vec4(r_view, 0.0)).xyz);
	vec3 reflection = sky(r_world, p);
	if (cliff_height > 0.0 && r_world.x < -0.01 && p.x > cliff_x) {
		float t = (p.x - cliff_x) / -r_world.x;
		float h = p.y + r_world.y * t;
		float along_z = p.z + r_world.z * t;
		float wall = (1.0 - smoothstep(cliff_height - 10.0, cliff_height + 4.0, h))
			* (1.0 - smoothstep(cliff_reach - 80.0, cliff_reach, abs(along_z)));
		vec3 rock = mix(haze_color * cliff_shade, haze_color, clamp(1.0 - exp(-t / 500.0), 0.0, 1.0)) * sky_energy;
		reflection = mix(reflection, rock, wall);
	}
	float hit = 0.0;
	vec3 march = VERTEX;
	float step_size = 0.35 + distance_to_eye * 0.012;
	vec2 hit_uv = vec2(0.0);
	for (int i = 0; i < reflection_steps; i++) {
		march += r_view * step_size;
		step_size *= 1.16;
		vec4 clip = PROJECTION_MATRIX * vec4(march, 1.0);
		vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0 || march.z > -0.05) {
			break;
		}
		float z = linear_depth(uv, INV_PROJECTION_MATRIX);
		float behind = z - march.z;
		if (behind > 0.0 && behind < step_size * 2.5 + 0.5) {
			// Refine between the last two points.
			vec3 lo = march - r_view * step_size / 1.16;
			vec3 hi = march;
			for (int j = 0; j < 5; j++) {
				vec3 mid = (lo + hi) * 0.5;
				vec4 c = PROJECTION_MATRIX * vec4(mid, 1.0);
				vec2 muv = c.xy / c.w * 0.5 + 0.5;
				if (linear_depth(muv, INV_PROJECTION_MATRIX) > mid.z) {
					hi = mid;
				} else {
					lo = mid;
				}
			}
			vec4 c = PROJECTION_MATRIX * vec4(hi, 1.0);
			hit_uv = c.xy / c.w * 0.5 + 0.5;
			vec2 edge = smoothstep(vec2(0.0), vec2(0.08), hit_uv) * (1.0 - smoothstep(vec2(0.92), vec2(1.0), hit_uv));
			hit = edge.x * edge.y;
			break;
		}
	}
	if (hit > 0.0) {
		// Soft, and drawn out up and down the screen as ripples draw a light out on calm water: three taps along the
		// screen's vertical, as long as the water is rough here.
		float streak = reflection_streak * length(slope) * (0.4 + 0.6 * fade);
		float blur = reflection_blur + 1.2 * raining;
		vec3 mirrored = textureLod(screen_texture, hit_uv, blur).rgb * 0.4;
		mirrored += textureLod(screen_texture, clamp(hit_uv + vec2(0.0, streak), 0.0, 1.0), blur + 0.5).rgb * 0.3;
		mirrored += textureLod(screen_texture, clamp(hit_uv - vec2(0.0, streak), 0.0, 1.0), blur + 0.5).rgb * 0.3;
		reflection = mix(reflection, mirrored, hit);
	}
	float cos_theta = clamp(dot(-view_dir, n_view), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - cos_theta, 5.0);
	fresnel = clamp(fresnel * reflection_strength, 0.0, 1.0);
	float down = -(INV_VIEW_MATRIX * vec4(view_dir, 0.0)).y;
	float graze = 1.0 - smoothstep(0.04, 0.7, down);
	fresnel = mix(fresnel, 1.0, horizon_sheen * graze * graze * smoothstep(sheen_height.x, sheen_height.y, CAMERA_POSITION_WORLD.y));
	// A cat's-paw breaks the mirror: it shows more of the darker sky overhead and less of the bright horizon.
	reflection *= 1.0 - catspaw_dark * paw;
	vec3 color = mix(water, reflection, fresnel);

	// The sun's glint through the overcast (a soft highlight; at dusk, low and warm).
	vec3 sun_view = normalize((VIEW_MATRIX * vec4(normalize(sun_direction), 0.0)).xyz);
	float glint = pow(max(dot(r_view, sun_view), 0.0), 220.0) * 6.0 + pow(max(dot(r_view, sun_view), 0.0), 18.0) * 0.08;
	color += sun_color * glint * sun_glint;

	// Foam where the water meets rock (the shore, posts): a thin broken lace right at the edge and a few drifting
	// bubbles a little further out, moving with the water; and the falls' churn, white at the plunge and carried out.
	// Only sampled where there is foam to draw (most of the sea is open water).
	float shore = 0.0;
	// Which way the bottom falls away here (the gradient of its depth over the surface): the shore faces that way.
	vec2 dpx = dFdx(p.xz);
	vec2 dpy = dFdy(p.xz);
	float ddx = dFdx(depth_below);
	float ddy = dFdy(depth_below);
	float det = dpx.x * dpy.y - dpx.y * dpy.x;
	vec2 seaward = abs(det) > 1e-8 ? vec2(ddx * dpy.y - ddy * dpx.y, dpx.x * ddy - dpy.x * ddx) / det : vec2(0.0);
	if (path < foam_width * 2.2) {
		float lace = texture(foam_noise, p.xz * 0.23 + drift * TIME * 3.0).r;
		float lace2 = texture(foam_noise, p.xz * 0.61 - drift.yx * TIME * 4.0).r;
		// Broken along the shore in stretches some metres long; strongest on the side facing the swell.
		float stretch = smoothstep(0.42, 0.7, texture(foam_noise, p.xz * 0.045 + vec2(0.61, 0.17)).r);
		float facing = length(seaward) > 0.02 ? dot(normalize(seaward), swell_from) : 0.0;
		float exposed = smoothstep(-0.3, 0.6, facing) * stretch;
		float edge_line = 1.0 - smoothstep(0.0, foam_width * 0.3, path);
		float bubbles = (1.0 - smoothstep(foam_width * 0.2, foam_width * 1.6, path)) * smoothstep(0.66, 0.88, lace * 0.6 + lace2 * 0.55);
		shore = clamp(edge_line * smoothstep(0.35, 0.7, lace * 0.5 + lace2 * 0.6) + bubbles * 0.5, 0.0, 1.0) * exposed;
	}
	float churn = 0.0;
	vec2 pool_uv = pool_area.z > 0.0 ? (p.xz - pool_area.xy) / pool_area.zw : vec2(-1.0);
	bool in_pool = pool_uv.x > 0.0 && pool_uv.y > 0.0 && pool_uv.x < 1.0 && pool_uv.y < 1.0;
	if (in_pool) {
		vec4 flow = texture(pool_flow, pool_uv);
		float wet = clamp(flow.a, 0.0, 1.0);
		float age = flow.g;
		float gather = clamp(flow.a - 1.0, 0.0, 1.0);
		// Carried with the water: the noise held to each streamline and moving along it at the water's pace.
		vec2 q = vec2(flow.r * pool_across, (age - TIME) * pool_along);
		// Turbulence: the streaks wander across the flow a little, slowly, so they never read as ruled lines; most near
		// the plunge, where the streamlines gather to a point.
		float boil = 1.0 + 2.5 * (1.0 - smoothstep(3.0, 10.0, falls_distance));
		q.x += (texture(foam_noise, p.xz * 0.05 + vec2(TIME * 0.007, 0.13)).r - 0.5) * 0.35 * boil;
		float sheet = texture(foam_noise, q).r;
		float fine = texture(foam_noise, q * vec2(2.6, 3.1) + vec2(0.31, 0.57)).r;
		float fresh = exp(-age / pool_fade);
		// Sheets of foam fresh from the plunge, tearing into streaks along the flow and then a net of thin lines.
		float sheets = smoothstep(0.62 - 0.3 * fresh, 0.82 - 0.2 * fresh, sheet * 0.75 + fine * 0.35) * smoothstep(0.08, 0.5, fresh);
		float ridge = 1.0 - abs(fine * 2.0 - 1.0);
		float lines = smoothstep(0.8, 0.94, ridge) * smoothstep(0.02, 0.25, fresh) * smoothstep(0.3, 0.6, sheet);
		// Old foam: rafts in the dead water and along the shore, barely moving.
		vec2 still = p.xz * 0.21 + vec2(TIME * 0.004, -TIME * 0.003);
		float raft = smoothstep(0.66, 0.84, texture(foam_noise, still).r * 0.7 + texture(foam_noise, still * 2.7 + 0.4).r * 0.4)
			* gather * smoothstep(0.0, 0.4, 1.0 - fresh) * (1.0 - smoothstep(10.0, 30.0, falls_distance));
		float core = 1.0 - smoothstep(falls_radius * 0.12, falls_radius * 0.4, falls_distance);
		vec2 edge = smoothstep(vec2(0.0), vec2(0.08), pool_uv) * (1.0 - smoothstep(vec2(0.92), vec2(1.0), pool_uv));
		churn = clamp(max(core * 0.9, max(sheets * 0.85, max(lines * 0.7, raft * 0.6))), 0.0, 1.0) * wet * edge.x * edge.y;
		foam_falls = max(foam_falls * (1.0 - wet), smoothstep(0.03, 0.2, fresh) * wet);
	} else if (foam_falls > 0.0) {
		// White at the plunge (under the churn's mound), then streaks and torn sheets carried out and on downstream,
		// thinning to lace and scattered flecks as they go.
		vec2 churned = plunge_foam(p.xz, falls_foot.xz);
		float core = 1.0 - smoothstep(falls_radius * 0.12, falls_radius * 0.4, falls_distance);
		// Broad sheets near the plunge, and a lace of foam lines (the noise's ridges: a connected net, not blobs)
		// further out, thinning as it goes.
		float sheets = smoothstep(0.42, 0.68, churned.x) * foam_falls * foam_falls;
		float ridge = 1.0 - abs(churned.y * 2.0 - 1.0);
		float lace = smoothstep(0.8 - 0.12 * foam_falls, 0.95 - 0.08 * foam_falls, ridge) * smoothstep(0.0, 0.25, foam_falls)
			* (0.55 + 0.45 * smoothstep(0.3, 0.6, churned.x));
		churn = clamp(max(core * 0.9, max(sheets * 0.8, lace * 0.75)), 0.0, 1.0);
	}
	// The ring round what cuts the water: a thin line hugging it, wider as the swell lifts against it and narrower as
	// it falls, broken into lace, and a few bubbles drifting off it.
	float ring = 0.0;
	if (contact < contact_range * 0.85) {
		float swell = nordic_swell(p.xz, swell_from, nordic_time);
		float lace = texture(foam_noise, p.xz * 0.9 + drift * TIME * 5.0).r;
		float lace2 = texture(foam_noise, p.xz * 2.3 - drift.yx * TIME * 7.0 + vec2(0.31, 0.17)).r;
		float width = 0.035 + 0.075 * swell;
		float line = 1.0 - smoothstep(width * 0.5, width, contact);
		float broken = smoothstep(0.25, 0.6, lace * 0.6 + lace2 * 0.5 + (1.0 - contact / width) * 0.25);
		float bubbles = (1.0 - smoothstep(width, width + 0.25 + 0.15 * swell, contact)) * smoothstep(0.62, 0.86, lace * 0.5 + lace2 * 0.65);
		ring = clamp(line * broken * (0.55 + 0.45 * swell) + bubbles * 0.45, 0.0, 1.0) * contact_foam;
	}
	float foam = clamp(max(max(shore * foam_amount, churn), ring), 0.0, 1.0) * mix(fade, 1.0, max(near_falls, foam_falls));
	color = mix(color, foam_color * (sky_fallback * 0.6 + 0.35) * nordic_sky_dim(), foam * 0.85);

	ALBEDO = color;
	ALPHA = 1.0;
}
