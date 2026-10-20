shader_type spatial;
// The map of the Nordic world on Genesis's reading table (scripts/nordic/interiors/genesis_cliff_house.gd): a printed
// chart after 01_site_plan.jpg, in ink on pale paper. The fjord cliff hatched along the west edge with the falls, the
// islands with their coastlines, water lines and contours, the boardwalks dotted between them, the homes in solid ink,
// a compass rose and a ruled border. UV: u west to east, v north to south. Lit like paper; it glows not at all.

uniform vec4 paper : source_color = vec4(0.86, 0.82, 0.72, 1.0);
uniform vec4 ink : source_color = vec4(0.17, 0.15, 0.13, 1.0);
uniform vec4 sea : source_color = vec4(0.66, 0.7, 0.69, 1.0);
uniform vec4 land_tint : source_color = vec4(0.88, 0.84, 0.72, 1.0);
uniform float aspect = 1.55;

// centre u, v and radii u, v (the same islands as the hall's glass model).
const vec4 ISLANDS[11] = vec4[](
	vec4(0.47, 0.5, 0.17, 0.32), vec4(0.18, 0.6, 0.09, 0.15), vec4(0.64, 0.1, 0.05, 0.07),
	vec4(0.67, 0.2, 0.05, 0.07), vec4(0.68, 0.38, 0.06, 0.08), vec4(0.84, 0.18, 0.07, 0.1),
	vec4(0.86, 0.42, 0.06, 0.09), vec4(0.92, 0.66, 0.07, 0.11), vec4(0.74, 0.62, 0.05, 0.07),
	vec4(0.65, 0.86, 0.05, 0.08), vec4(0.79, 0.53, 0.04, 0.05));
// Boardwalks: segments a.xy -> a.zw.
const vec4 WALKS[12] = vec4[](
	vec4(0.4, 0.43, 0.29, 0.43), vec4(0.29, 0.43, 0.24, 0.37), vec4(0.24, 0.37, 0.12, 0.37),
	vec4(0.12, 0.37, 0.09, 0.17), vec4(0.24, 0.37, 0.23, 0.47), vec4(0.55, 0.5, 0.63, 0.5),
	vec4(0.63, 0.5, 0.68, 0.38), vec4(0.68, 0.38, 0.73, 0.25), vec4(0.73, 0.25, 0.81, 0.2),
	vec4(0.63, 0.5, 0.86, 0.43), vec4(0.63, 0.5, 0.74, 0.62), vec4(0.74, 0.62, 0.89, 0.66));
// Homes: centre u, v, half sizes u, v (the lodge's two wings, the hall, the post, the cliff house).
const vec4 HOMES[5] = vec4[](
	vec4(0.45, 0.475, 0.035, 0.022), vec4(0.425, 0.44, 0.012, 0.04), vec4(0.18, 0.6, 0.014, 0.075),
	vec4(0.84, 0.17, 0.012, 0.022), vec4(0.09, 0.16, 0.01, 0.014));

float hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amplitude = 0.5;
	for (int k = 0; k < 5; k++) {
		total += noise(p) * amplitude;
		p = p * 2.03 + 17.1;
		amplitude *= 0.5;
	}
	return total;
}

float cliff_edge(float v) {
	return 0.12 + 0.025 * sin(v * 19.0) + 0.02 * sin(v * 7.0 + 1.0);
}

// Above zero on land, rising inland; the cliff steepest.
float height(vec2 uv) {
	float best = -1.0;
	for (int i = 0; i < 11; i++) {
		vec2 d = (uv - ISLANDS[i].xy) / ISLANDS[i].zw;
		best = max(best, 1.0 - length(d));
	}
	best = best * 0.6 + (fbm(uv * 11.0) - 0.5) * 0.3;
	float cliff = (cliff_edge(uv.y) + (fbm(uv * vec2(5.0, 23.0)) - 0.5) * 0.03 - uv.x) * 9.0;
	return max(best, cliff);
}

float line(float value, float spacing) {
	float f = abs(fract(value / spacing + 0.5) - 0.5) * spacing;
	return 1.0 - smoothstep(0.0, fwidth(value) * 1.2, f);
}

float segment(vec2 p, vec2 a, vec2 b, out float along) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	along = h * length(ba);
	return length(pa - ba * h);
}

void fragment() {
	vec2 uv = UV;
	vec2 p = vec2(uv.x * aspect, uv.y);
	float h = height(uv);
	float grain = fbm(uv * vec2(60.0, 40.0));
	vec3 colour = paper.rgb * (0.94 + 0.08 * grain);
	float ink_amount = 0.0;
	if (h < 0.0) {
		colour = mix(colour, sea.rgb, 0.5);
		// Water lines echoing the coasts, fading out to sea; a fine ruled hatch.
		float depth = -h;
		ink_amount += line(h, 0.045) * 0.45 * (1.0 - smoothstep(0.02, 0.2, depth));
		ink_amount += line(uv.y, 0.006) * 0.12;
	} else {
		colour = mix(colour, land_tint.rgb, 0.6);
		ink_amount += line(h, 0.11) * 0.35;
		if (uv.x < cliff_edge(uv.y) + 0.03) {
			// The cliff: dense hatching across the slope.
			float hatch = abs(fract((p.x * 2.0 + p.y) * 90.0) - 0.5);
			ink_amount += (1.0 - smoothstep(0.08, 0.2, hatch)) * 0.55 * smoothstep(0.0, 0.25, h);
		}
	}
	// The coastline.
	ink_amount += 1.0 - smoothstep(0.0, fwidth(h) * 1.6, abs(h));
	// The falls: a pale ribbon down the cliff face.
	float falls = abs(uv.y - 0.37 - 0.02 * sin(uv.x * 60.0)) - 0.01;
	if (uv.x < cliff_edge(0.37) + 0.02 && uv.x > 0.02) {
		colour = mix(colour, paper.rgb * 1.05, 1.0 - smoothstep(0.0, 0.004, falls));
		ink_amount *= smoothstep(0.0, 0.006, falls);
	}
	// Boardwalks: dotted.
	for (int i = 0; i < 12; i++) {
		float along;
		float d = segment(p, WALKS[i].xy * vec2(aspect, 1.0), WALKS[i].zw * vec2(aspect, 1.0), along);
		float dash = step(0.45, fract(along * 140.0));
		ink_amount += (1.0 - smoothstep(0.0018, 0.0032, d)) * dash * 0.9;
	}
	// Homes.
	for (int i = 0; i < 5; i++) {
		vec2 d = abs(uv - HOMES[i].xy) - HOMES[i].zw;
		ink_amount += 1.0 - smoothstep(0.0, 0.0015, max(d.x, d.y));
	}
	// A compass rose in the south-east.
	vec2 c = (p - vec2(0.93 * aspect, 0.84));
	float r = length(c);
	float a = atan(c.y, c.x);
	float star = 0.055 * (0.25 + 0.75 * pow(abs(cos(a * 2.0)), 6.0));
	ink_amount += (1.0 - smoothstep(0.0, 0.002, abs(r - star))) * 0.9;
	ink_amount += (1.0 - smoothstep(0.0, 0.0015, abs(r - 0.03))) * 0.6;
	ink_amount += (1.0 - smoothstep(0.0, 0.0015, abs(c.x))) * step(r, 0.075) * 0.7;
	// The ruled border, double.
	vec2 e = min(uv, 1.0 - uv) * vec2(aspect, 1.0);
	float edge = min(e.x, e.y);
	ink_amount += (1.0 - smoothstep(0.0, 0.0015, abs(edge - 0.025))) + (1.0 - smoothstep(0.0, 0.001, abs(edge - 0.035))) * 0.7;
	colour = mix(colour, ink.rgb, clamp(ink_amount, 0.0, 1.0) * (0.85 + 0.15 * grain));
	// Old paper darkens towards its edges.
	colour *= 1.0 - 0.12 * smoothstep(0.03, 0.0, edge);
	ALBEDO = colour;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
