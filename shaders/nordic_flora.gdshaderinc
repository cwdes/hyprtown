// The Nordic forest's shared vertex work (scripts/nordic/forest.gd): which level of detail each tree or plant shows,
// how levels cross-fade, how the ground cover thins out with distance, and the wind. Included by
// nordic_needles.gdshader (needle and leaf cards) and nordic_bark.gdshader (trunks, limbs, dead wood, stones).
//
// Each MultiMesh holds one level of detail of one variant in one cell. Every instance decides for itself, from its
// own distance to the main camera (MAIN_CAM_INV_VIEW_MATRIX: the same in the shadow passes, so a tree's shadow is
// the tree that is drawn), how much of this level it shows. Two levels never swap at once: across `lod_fade` metres
// either side of their boundary the far one dissolves in and the near one dissolves out (flora_cross(), the fragment
// keeping a pixel by a noise fixed to the model, so the dissolve doesn't crawl over the screen and the anti-aliasing
// blends it), and a per-instance offset (INSTANCE_CUSTOM.y) spreads the boundary over `lod_dither` metres so a stand
// changes tree by tree. An instance that shows none of this level collapses to its origin (no area, nothing
// rasterised). Ground cover also thins: each plant shrinks into the ground as the density left at its distance falls
// to its own threshold (INSTANCE_CUSTOM.z), so plants go one by one, the sparse ones first, and none pops.

#include "res://shaders/nordic_wind.gdshaderinc"

uniform float lod_begin = 0.0;
uniform float lod_end = 1.0e6;
uniform float lod_dither = 6.0;
// How many metres the cross-fade at this level's near boundary (`lod_begin`) and far one (`lod_end`) takes.
uniform float lod_fade_in = 0.0;
uniform float lod_fade_out = 0.0;
// 1: the far level dissolves in fully before the near one starts to go (needle cards, so a crown is never thinner
// than either level); 0: both at once over the same metres, by the same noise (wood, whose levels lie in the same
// place and would fight for the same pixels if both were whole).
uniform float lod_overlap = 1.0;
uniform float thin_begin = 1.0e6;
uniform float thin_end = 1.0e6;
// Over how much of the density a thinning plant shrinks away (a share: 0.15 spreads it over 15% of the thinning).
uniform float thin_soft = 0.15;
// Where the levels are chosen from: the camera when w is 0, else xyz (tools/walk_film.gd draws a frame with the
// previous step's eye to see exactly what changing level costs).
uniform vec4 lod_eye = vec4(0.0);
// Wind: how far (m) a twig tip with a wind weight of 1 moves, and how much a whole tree sways per metre of height.
uniform float sway = 0.04;
uniform float trunk_sway = 0.0005;
uniform float sway_speed = 1.0;

// The instance at `origin`'s distance from where levels are chosen.
float flora_distance(vec3 origin, vec3 camera) {
	return distance(origin, mix(camera, lod_eye.xyz, lod_eye.w));
}

// How far through this level's two cross-fades the instance is: x 0..1 into its near boundary (1: past it, this level
// fully in), y 0..1 into its far one (0: not there yet). A pixel of this level shows while its noise n is under x and
// at least y; the instance is drawn at all while x > 0 and y < 1.
vec2 flora_cross(float d, vec4 custom) {
	float shift = custom.y * lod_dither;
	float lead_in = 0.5 + 0.5 * lod_overlap;
	float lead_out = 0.5 - 0.5 * lod_overlap;
	float x = 1.0;
	if (lod_begin > 0.0) {
		float w = max(lod_fade_in, 0.001);
		x = clamp((d - (lod_begin + shift)) / w + lead_in, 0.0, 1.0);
	}
	float y = 0.0;
	if (lod_end < 1.0e5) {
		float w = max(lod_fade_out, 0.001);
		y = clamp((d - (lod_end + shift)) / w + lead_out, 0.0, 1.0);
	}
	return vec2(x, y);
}

// A plant's size as the ground cover thins (1 until its turn, then down to 0); always 1 for trees (thin_begin far).
float flora_grow(float d, vec4 custom) {
	float density = 1.0 - smoothstep(thin_begin, thin_end, d);
	return clamp((density * (1.0 + thin_soft) - custom.z) / thin_soft, 0.0, 1.0);
}

// 1 when any of this level of the instance is drawn.
float flora_drawn(vec2 cross, float grow) {
	return step(0.0001, cross.x) * (1.0 - step(0.9999, cross.y)) * step(0.0001, grow);
}

// Whether a pixel with noise `n` (0..1, fixed to the model) shows in the cross-fade `cross`.
bool flora_shows(vec2 cross, float n) {
	return n < cross.x && n >= cross.y;
}

// A noise 0..1, the same for the same cell of `p` (a point on the model, or its texture coordinate).
float flora_noise(vec3 p) {
	vec3 q = fract(p * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.x + q.y) * q.z);
}

// The limbs (research/materials_vegetation.md 5.6: hierarchy on top of the shared gust): every vertex of a limb, its
// branches and its tufts turns about the limb's base (CUSTOM0.xyz, model space, written by tools/blender/flora/geom.py
// from the glTF's TEXCOORD_2 and _3), by its flexibility (CUSTOM0.w; 0 for the trunk and for every plant, which leaves
// them to flora_wind() alone): leaning downwind as a gust passes and bobbing on its own, so limbs move as rigid arms
// (they keep their length) rather than every card sliding by itself. `limb_sway` scales it.
uniform float limb_sway = 1.0;

vec3 flora_rotate(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}

vec3 flora_limb(vec3 vertex, vec4 pivot, vec3 origin, mat3 basis, float time) {
	if (pivot.w <= 0.0 || limb_sway <= 0.0) {
		return vertex;
	}
	vec3 arm = vertex - pivot.xyz;
	vec3 wind = transpose(basis) * vec3(NORDIC_WIND.x, 0.0, NORDIC_WIND.y);
	wind = normalize(vec3(wind.x, 0.0, wind.z) + vec3(1e-4, 0.0, 0.0));
	// A limb answers a little after the twigs (nordic_wind.gdshaderinc, the motion hierarchy).
	float gust = nordic_gust_late(origin.xz, time, NORDIC_LIMB_LAG);
	float phase = dot(pivot.xyz, vec3(1.7, 0.9, 1.3)) + origin.x * 0.21 + origin.z * 0.17;
	float flex = pivot.w * limb_sway;
	// Downwind: a push that swells with the gust and eases between its pulses.
	float push = flex * (0.01 + 0.045 * gust) * (0.6 + 0.4 * sin(time * 0.75 + phase));
	arm = flora_rotate(arm, normalize(cross(vec3(0.0, 1.0, 0.0), wind)), push);
	// Its own bob, up and down about its base, quicker on the lighter limbs.
	vec3 across = cross(arm, vec3(0.0, 1.0, 0.0));
	if (dot(across, across) > 1e-6) {
		float bob = flex * (0.008 + 0.02 * gust) * sin(time * (1.3 + 0.9 * flex) + phase * 1.7);
		arm = flora_rotate(arm, normalize(across), bob);
	}
	return pivot.xyz + arm;
}

// Grass and herbs lean downwind as a gust passes (the grass-depth round): every vertex moves along the wind (model
// space) by its wind weight squared (a blade's tip most, its foot not at all) and a little down, by `wind_lean` metres at
// a full gust and a sixth of that in a lull, so the gusts are seen running over the heath as bands of bowed grass, not
// only as a quicker shimmer. Its own small sway on top, a little out of step from plant to plant.
uniform float wind_lean = 0.0;

vec3 flora_lean(vec3 vertex, float weight, vec3 origin, mat3 basis, float time) {
	if (wind_lean <= 0.0) {
		return vec3(0.0);
	}
	vec3 wind = transpose(basis) * vec3(NORDIC_WIND.x, 0.0, NORDIC_WIND.y);
	float scale = max(length(basis[0]), 1e-3);
	// In model space, so the instance's scale is divided out: `wind_lean` is metres in the world.
	wind = normalize(vec3(wind.x, 0.0, wind.z) + vec3(1e-4, 0.0, 0.0)) / scale;
	float gust = nordic_gust(origin.xz, time);
	float phase = origin.x * 0.37 + origin.z * 0.29;
	float bow = wind_lean * weight * weight * (0.16 + 0.84 * gust) * (0.85 + 0.15 * sin(time * 1.7 + phase));
	return wind * bow - vec3(0.0, 0.35 * bow * weight, 0.0) / scale;
}

// How far a vertex moves in the wind (model space): the twig's flutter by its weight, the crown's slow sway by height.
// Both swell as a gust of the world's one wind (nordic_wind.gdshaderinc) passes the plant's origin and settle in a lull,
// so gusts are seen travelling across the stands and the heath.
vec3 flora_wind(vec3 vertex, float weight, vec3 origin, float time) {
	float phase = origin.x * 0.21 + origin.z * 0.17;
	float t = time * sway_speed;
	float gust = nordic_gust(origin.xz, time);
	float strength = mix(0.55, 1.6, gust);
	// The trunk and crown's slow sway takes the gust late and smoothed (nordic_gust_heavy()); the flutter at once.
	float heavy = mix(0.55, 1.6, nordic_gust_heavy(origin.xz, time));
	vec3 slow = vec3(sin(t * 0.55 + phase), 0.0, sin(t * 0.43 + phase * 1.3 + 1.7) * 0.6) * heavy;
	vec3 quick = vec3(sin(t * 2.1 + phase * 3.0 + vertex.y), sin(t * 2.7 + vertex.x * 2.0) * 0.4, sin(t * 1.9 + vertex.z * 2.0)) * strength;
	float height = max(vertex.y, 0.0);
	return slow * height * height * trunk_sway + quick * sway * weight;
}
