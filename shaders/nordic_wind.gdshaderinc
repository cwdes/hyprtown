// The Nordic world's one wind (LOOK_PLAYBOOK action 11; after Ghost of Tsushima's shared wind): a prevailing
// south-westerly, blowing toward the north-east, with gusts that travel across the world in its direction, so a gust is
// seen crossing a stand of pines, then the heath, then a bank of mist, rather than every plant swaying in a sine of its
// own. Analytic (no texture), so every shader that includes it reads the same field at the same moment: the trees and
// the ground cover (nordic_flora.gdshaderinc), the mist's drift (nordic_mist.gdshader) and the sea's cat's-paws.
// scripts/nordic/wind.gd is the CPU's copy (gust(), swell(), term for term; tests/nordic_wind_test.gd checks the two
// agree), so the ambience, the moored boat and the gulls follow the same gusts. Both read one clock: `nordic_time`, set
// every frame by wind.gd. Use it, never TIME (which drifts from the engine's time and wraps at its own rollover).

#ifndef NORDIC_WIND_INCLUDED
#define NORDIC_WIND_INCLUDED

#ifndef NORDIC_TIME_DECLARED
#define NORDIC_TIME_DECLARED
global uniform float nordic_time;
#endif
// The weather (nordic_weather.w, its storm: scripts/nordic/weather.gd) makes the gusts stronger and the lulls shorter.
#include "res://shaders/nordic_weather.gdshaderinc"

// Toward the north-east (x east, z south: north is -z), in metres per second as the gusts travel.
const vec2 NORDIC_WIND = vec2(0.7071, -0.7071);
const float NORDIC_GUST_SPEED = 6.0;

// How gusty it is at `p` (world x, z) at `time`: 0 in a lull, 1 in a gust. Broad bands a hundred-odd metres apart, bent
// and broken across the wind so they are not straight fronts, about 20 to 25 seconds apart at any one place. In a storm
// (the weather's) the lulls are shorter and the gusts up to 1.4 times as strong.
float nordic_gust(vec2 p, float time) {
	vec2 across_wind = vec2(-NORDIC_WIND.y, NORDIC_WIND.x);
	float along = dot(p, NORDIC_WIND) - time * NORDIC_GUST_SPEED;
	float across = dot(p, across_wind);
	float w = sin(along * 0.045 + 1.7 * sin(across * 0.031)) * 0.6
		+ sin(along * 0.11 + across * 0.07 + 0.8 * sin(along * 0.02)) * 0.4;
	float storm = nordic_weather.w;
	return smoothstep(-0.25 - 0.35 * storm, 0.9, w) * (1.0 + 0.4 * storm);
}

// The motion hierarchy (docs/research/case_studies_life.md, action 19): big, heavy things answer a gust late and
// smoothly, small ones at once. A trunk and its crown take the gust as it was NORDIC_TRUNK_LAG seconds ago here (the
// gust a few metres downwind of it now), averaged with half and one and a half lags, so the trunk leans into a gust
// about a second after the heath and the needles show it and eases out of it as slowly; a limb takes it
// NORDIC_LIMB_LAG late; needles, twigs and the heath (flora_wind()'s quick part) take nordic_gust() at once.
const float NORDIC_TRUNK_LAG = 1.1;
const float NORDIC_LIMB_LAG = 0.4;

float nordic_gust_late(vec2 p, float time, float lag) {
	return nordic_gust(p, time - lag);
}

float nordic_gust_heavy(vec2 p, float time) {
	return (nordic_gust(p, time - NORDIC_TRUNK_LAG * 0.5) + 2.0 * nordic_gust(p, time - NORDIC_TRUNK_LAG)
		+ nordic_gust(p, time - NORDIC_TRUNK_LAG * 1.5)) * 0.25;
}

// The long, slow swell from the open sea (`from`, the sea's swell_from), 0 in a trough to 1 on a crest at `p` (world x,
// z): the foam round every pile and the wet strip on it breathe with it, and the moored boat rides it (wind.gd swell()).
float nordic_swell(vec2 p, vec2 from, float time) {
	float main = sin(time * 1.1 + dot(p, from) * 0.6) * 0.5 + 0.5;
	float cross = sin(time * 0.63 + dot(p, vec2(-from.y, from.x)) * 0.9) * 0.5 + 0.5;
	return main * 0.7 + cross * 0.3;
}

#endif
