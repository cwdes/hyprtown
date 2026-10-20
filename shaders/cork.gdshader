shader_type spatial;
// Cork board (the Project Lab's pin board, scripts/nordic/interiors/pin_board.gd): granules of three browns at
// two scales, a few dark pits, a fine bump, matte. Object-space, so a board of any size keeps the granule's size.
render_mode cull_back;

uniform vec3 base_colour : source_color = vec3(0.5, 0.36, 0.23);
uniform vec3 dark_colour : source_color = vec3(0.34, 0.23, 0.14);
uniform vec3 light_colour : source_color = vec3(0.64, 0.49, 0.33);
uniform float granule = 140.0; // granules per metre
uniform float bump = 0.55;

varying vec3 local_pos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float cells(vec2 p) {
	// Distance to the nearest of a jittered grid of points: round granules.
	vec2 i = floor(p);
	vec2 f = fract(p);
	float best = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 c = o + vec2(hash(i + o), hash(i + o + 17.0));
			best = min(best, length(c - f));
		}
	}
	return best;
}

void vertex() {
	local_pos = VERTEX;
}

float height_at(vec2 p) {
	float g = cells(p * granule);
	float big = noise(p * granule * 0.18);
	return (1.0 - g) * 0.7 + big * 0.3;
}

void fragment() {
	vec2 p = local_pos.xy;
	float g = cells(p * granule);
	float shade = noise(p * granule * 0.35);
	float tone = noise(p * granule * 0.08 + 3.1);
	vec3 col = mix(base_colour, light_colour, smoothstep(0.35, 0.9, shade) * 0.8);
	col = mix(col, dark_colour, smoothstep(0.55, 0.95, g) * 0.6);
	// A few darker pits: the gaps between granules at a coarser scale, round, never square.
	col = mix(col, dark_colour * 0.75, smoothstep(0.82, 0.95, cells(p * granule * 0.31 + 7.3)) * 0.7);
	col *= 0.9 + tone * 0.14;
	ALBEDO = col;
	ROUGHNESS = 0.96;
	SPECULAR = 0.2;
	float e = 0.5 / granule;
	float h0 = height_at(p);
	float hx = height_at(p + vec2(e, 0.0));
	float hy = height_at(p + vec2(0.0, e));
	NORMAL_MAP = normalize(vec3((h0 - hx) * bump * 4.0, (h0 - hy) * bump * 4.0, 1.0)) * 0.5 + 0.5;
}
