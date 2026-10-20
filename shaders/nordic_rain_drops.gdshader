shader_type particles;
// The rain near the camera (scripts/nordic/rain.gd; docs/research/case_studies_life.md action 6), on the GPU: a box of
// drops round the eye (the global `nordic_eye`, the camera the world is seen from), each falling and drifting downwind
// with the world's one wind (nordic_wind.gdshaderinc: harder in a gust, more in a storm), wrapped round the box as the
// eye moves, so the rain is as thick wherever you stand and nothing has to be spawned. A drop ends where it meets the
// top of whatever stops rain (`floor_map`, scripts/nordic/rain_map.gd: the roofs, the decks, the ground and the
// rocks seen from straight above; the sea outside it), so there is never rain inside a room or under the deck's roof,
// and near the eye it splashes there (a splash particle, the sub-emitter). It stays hidden until it wraps back to the
// top. How many show is the rain (nordic_weather.x): each drop has a rank and shows while the rain is above it.
// The last `drips` particles are drips instead: each hangs at a point along a roof's edge (`drip_points`, found from
// the rain map by rain.gd), falls under gravity to the floor below it, splashes and waits a moment before the next;
// they keep coming for a while after the rain stops, as the roofs drain (the weather's wetness, nordic_weather.y).
// Writes each particle's transform as the streak's frame (rain.gdshader draws it): x across, y along its fall, scaled
// to the streak's length; COLOR.a is whether it shows.
render_mode disable_velocity, disable_force;

#include "res://shaders/nordic_wind.gdshaderinc"

global uniform vec3 nordic_eye;

// The box round the eye (m): its width and depth, its height, and how far its top is above the eye.
uniform vec3 box = vec3(24.0, 20.0, 24.0);
uniform float above = 12.0;
// How fast drops fall (m/s, each a little faster or slower), and a streak's length (m: the fall in a camera's
// exposure) and a drip's.
uniform float fall = 8.5;
uniform float streak = 0.6;
uniform float drip_streak = 0.07;
// How many of the particles are rain (the rest are drips).
uniform int drops = 6000;
// The floor (scripts/nordic/rain_map.gd): r its height / 100 over floor_rect (x, z, width, depth); 0 is the sea.
uniform sampler2D floor_map : filter_linear, repeat_disable;
uniform vec4 floor_rect = vec4(0.0);
// The drips' points (rain.gd): xyz where each hangs, w the floor under it; drip_count of them, 256 a row.
uniform sampler2D drip_points : filter_nearest, repeat_disable;
uniform int drip_count = 0;
// Splashes only within this far of the eye (m), and drips only shown this near.
uniform float splash_near = 14.0;
uniform float drip_near = 26.0;

uint nordic_rain_pcg(uint v) {
	uint state = v * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

float nordic_rain_random(uint v) {
	return float(nordic_rain_pcg(v)) / 4294967295.0;
}

float floor_at(vec2 p) {
	vec2 uv = (p - floor_rect.xy) / floor_rect.zw;
	if (floor_rect.z <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 0.0;
	}
	return textureLod(floor_map, uv, 0.0).r * 100.0;
}

// The streak's frame: y along `along` (scaled to `length`), x across it, z the third.
mat4 frame(vec3 at, vec3 along, float length) {
	vec3 dir = normalize(along);
	vec3 side = normalize(cross(dir, abs(dir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	return mat4(vec4(side, 0.0), vec4(dir * length, 0.0), vec4(cross(side, dir), 0.0), vec4(at, 1.0));
}

void start() {
	uint seed = INDEX * 3u + 17u;
	CUSTOM = vec4(nordic_rain_random(seed), 1.0, nordic_rain_random(seed + 1u) * 2.0, 0.0);
	COLOR = vec4(1.0, 1.0, 1.0, 0.0);
	if (int(INDEX) < drops) {
		vec3 r = vec3(nordic_rain_random(seed + 2u), nordic_rain_random(seed + 3u), nordic_rain_random(seed + 4u));
		vec3 at = nordic_eye + vec3((r.x - 0.5) * box.x, 0.0, (r.z - 0.5) * box.z);
		// Born somewhere between the floor here (or the box's foot) and its top, falling.
		float lowest = max(floor_at(at.xz), nordic_eye.y + above - box.y);
		at.y = mix(lowest, nordic_eye.y + above, r.y);
		TRANSFORM = frame(at, vec3(0.0, -1.0, 0.0), streak);
		CUSTOM.y = at.y < floor_at(at.xz) ? 1.0 : 0.0;
	} else {
		TRANSFORM = frame(vec3(0.0, -1000.0, 0.0), vec3(0.0, -1.0, 0.0), drip_streak);
	}
}

void process() {
	// CUSTOM: x the drop's rank (it shows while the rain is above it), y 1 while it is hidden (struck, or waiting to
	// drip), z a drip's wait (s), w a drip's speed (m/s).
	vec3 at = TRANSFORM[3].xyz;
	bool shows = false;
	// A splash where it struck this frame (y < -500: none), x z and the floor's height, and whether on water.
	vec4 struck = vec4(0.0, -1000.0, 0.0, 0.0);
	if (int(INDEX) < drops) {
		float gust = nordic_gust(at.xz, nordic_time);
		vec2 drift = NORDIC_WIND * (1.0 + 3.0 * gust) * (0.7 + 0.8 * nordic_weather.w);
		vec3 velocity = vec3(drift.x, -fall * (0.85 + 0.3 * CUSTOM.z * 0.5), drift.y);
		at += velocity * DELTA;
		vec3 rel = at - nordic_eye;
		vec3 half_box = box * 0.5;
		bool wrapped = false;
		if (abs(rel.x) > half_box.x) {
			rel.x = mod(rel.x + half_box.x, box.x) - half_box.x;
			wrapped = true;
		}
		if (abs(rel.z) > half_box.z) {
			rel.z = mod(rel.z + half_box.z, box.z) - half_box.z;
			wrapped = true;
		}
		if (rel.y < above - box.y || rel.y > above) {
			rel.y = mod(rel.y - (above - box.y), box.y) + (above - box.y);
			wrapped = true;
		}
		at = nordic_eye + rel;
		float ground = floor_at(at.xz);
		bool rains = CUSTOM.x < nordic_weather.x;
		if (wrapped) {
			CUSTOM.y = at.y < ground ? 1.0 : 0.0;
		} else if (CUSTOM.y < 0.5 && at.y < ground) {
			CUSTOM.y = 1.0;
			if (rains && distance(at, nordic_eye) < splash_near) {
				struck = vec4(at.x, ground, at.z, ground <= 0.02 ? 1.0 : 0.0);
			}
		}
		shows = rains && CUSTOM.y < 0.5;
		TRANSFORM = frame(at, velocity, streak);
	} else {
		int k = int(INDEX) - drops;
		float draining = max(nordic_weather.x, nordic_weather.y * 0.55);
		vec4 point = k < drip_count ? texelFetch(drip_points, ivec2(k % 256, k / 256), 0) : vec4(0.0, -1000.0, 0.0, -1000.0);
		if (k >= drip_count || draining < 0.02) {
			// No drip here (or the roofs have drained): it waits, hidden, at its edge.
			CUSTOM.y = 1.0;
			CUSTOM.z = max(CUSTOM.z, 0.1);
		}
		uint seed = INDEX * 7u + uint(TIME * 3.0);
		if (CUSTOM.y > 0.5) {
			// Waiting at the edge: a drop gathers; the harder it rains the sooner it falls.
			CUSTOM.z -= DELTA * draining;
			at = point.xyz;
			if (CUSTOM.z <= 0.0) {
				CUSTOM.y = 0.0;
				CUSTOM.w = 0.0;
			}
		} else {
			CUSTOM.w += 9.8 * DELTA;
			at.y -= CUSTOM.w * DELTA;
			if (at.y < point.w) {
				if (distance(at, nordic_eye) < splash_near) {
					struck = vec4(at.x, point.w, at.z, point.w <= 0.02 ? 1.0 : 0.0);
				}
				CUSTOM.y = 1.0;
				CUSTOM.z = 0.25 + 1.6 * nordic_rain_random(seed);
				at = point.xyz;
			}
		}
		shows = CUSTOM.y < 0.5 && distance(at, nordic_eye) < drip_near;
		TRANSFORM = frame(at, vec3(0.0, -1.0, 0.0), drip_streak + CUSTOM.w * 0.012);
	}
	COLOR.a = shows ? 1.0 : 0.0;
	if (struck.y > -500.0) {
		mat4 where = mat4(1.0);
		where[3].xyz = struck.xyz;
		emit_subparticle(where, vec3(0.0), vec4(1.0), vec4(struck.w, 0.0, 0.0, 0.0), FLAG_EMIT_POSITION | FLAG_EMIT_CUSTOM);
	}
}
