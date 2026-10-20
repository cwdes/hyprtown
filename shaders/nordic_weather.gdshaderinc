// The Nordic world's weather (scripts/nordic/weather.gd; docs/research/case_studies_life.md actions 6 and 7), as every
// shader that answers it reads it: one global, set by the weather node whenever it changes (never per material, so a
// change costs one small buffer update and no material is touched):
//   nordic_weather.x  rain: how hard it is raining now (0 none, about 0.3 a drizzle, 1 heavy rain)
//   nordic_weather.y  wetness the weather adds over the light's own: rises over a minute or two of rain and dries over
//                     several minutes after it stops (the shine goes before the dark: nordic_wet.gdshader)
//   nordic_weather.z  gloom: the cloud thickening and the air filling, ahead of the rain and lifting after it
//   nordic_weather.w  storm: how much stronger the gusts are (nordic_wind.gdshaderinc nordic_gust())
// All four are 0 in calm weather, and every term below is then exactly the calm world's.

#ifndef NORDIC_WEATHER_INCLUDED
#define NORDIC_WEATHER_INCLUDED

global uniform vec4 nordic_weather;
// The world's clock (scripts/nordic/wind.gd), as nordic_wind.gdshaderinc declares it.
#ifndef NORDIC_TIME_DECLARED
#define NORDIC_TIME_DECLARED
global uniform float nordic_time;
#endif

// How dark the sky is at full gloom, as the Environment's background energy takes it (scripts/nordic/light.gd
// WEATHER "sky"), for what draws the sky itself, unshaded (the sea's mirror of it).
const float NORDIC_GLOOM_SKY = 0.66;

float nordic_sky_dim() {
	return mix(1.0, NORDIC_GLOOM_SKY, clamp(nordic_weather.z, 0.0, 1.0));
}

// A light wetness raised toward soaked by the weather's (`share` of the way at full weather wetness).
float nordic_wetness(float base, float share) {
	return mix(base, 1.0, clamp(nordic_weather.y, 0.0, 1.0) * share);
}

vec3 nordic_rain_hash(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

// Rings spreading from raindrops striking still water (Lagarde, "Water drop 2b": a ring per drop, each its own place
// and time, in layers that fill in as the rain thickens), at `p` (world x, z, metres) on the clock `t`: the water's
// slope (x, z), to add to a surface's own. One drop a `cell` (metres) a period in each of two offset layers, a cell
// taking part only while `rain` is above its own draw, so a drizzle rings here and there and heavy rain everywhere.
// Each ring runs out to half a cell over its life, a short wave packet thinning as it spreads. `pixel` is how many
// metres a pixel covers there (fwidth of p): rings fade out before they shrink to a few pixels, so they never shimmer.
vec2 nordic_rain_ripples(vec2 p, float t, float rain, float cell, float pixel) {
	float detail = 1.0 - smoothstep(cell * 0.06, cell * 0.16, pixel);
	if (rain <= 0.001 || detail <= 0.0) {
		return vec2(0.0);
	}
	vec2 slope = vec2(0.0);
	for (int layer = 0; layer < 2; layer++) {
		vec2 q = p / cell + vec2(float(layer) * 0.37, float(layer) * 0.71);
		vec2 base = floor(q - 0.5);
		for (int i = 0; i < 2; i++) {
			for (int j = 0; j < 2; j++) {
				vec2 c = base + vec2(float(i), float(j));
				vec3 h = nordic_rain_hash(c + float(layer) * 17.0);
				vec3 k = nordic_rain_hash(c.yx + 3.7 + float(layer) * 5.0);
				float period = 0.7 + 0.8 * h.z;
				float cycle = t / period + h.x;
				// Each period the cell's drop lands somewhere new, and only when the rain is heavy enough for it.
				vec3 e = nordic_rain_hash(c + floor(cycle) * 1.31);
				if (e.z > rain) {
					continue;
				}
				float age = fract(cycle);
				vec2 d = q - (c + 0.2 + 0.6 * e.xy);
				float dist = length(d);
				float x = (dist - age * 0.5) * 18.0;
				float wave = cos(x * 3.14159) * exp(-x * x * 0.6);
				slope += d / max(dist, 1e-3) * wave * (1.0 - age) * (1.0 - age) * (0.6 + 0.4 * k.x);
			}
		}
	}
	return slope * detail;
}

#endif
