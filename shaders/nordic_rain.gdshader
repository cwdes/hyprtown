shader_type spatial;
// The rain's drops and splashes as drawn (scripts/nordic/rain.gd; the particles are shaders/nordic_rain_drops.gdshader
// and nordic_rain_splash.gdshader): a drop is a thin streak along its fall (its length the fall in a camera's
// exposure), turned about its axis to face the eye and never thinner than `min_pixels` on screen (a thinner one is
// drawn wider and fainter by as much, so it neither vanishes nor shimmers as it crosses pixels); a splash is a small
// crown of droplets thrown up and out where a drop struck, standing upright toward the eye, gone in a third of a
// second. Water, so mostly see-through: lit by the sky's ambient and, strongly when a light is behind it (a lamp, a
// lit window), by forward scattering, so the rain glints in the lamps' pools and against the windows. No shadows: no
// rain falls where a roof's shadow would be.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords, specular_disabled;

// A splash (true) or a drop.
uniform bool splash = false;
// A drop gathers light from the whole sky round it, so it reads brighter than a matte surface would: its colour is
// over 1 (`gather`), against the dark trees, rock and decks it shows; against the sky it all but vanishes, as rain does.
uniform vec3 water_color : source_color = vec3(0.74, 0.77, 0.8);
uniform float gather = 2.4;
uniform float opacity = 0.55;
// A streak's width (m) and its least width on screen (pixels); how near the eye it fades (m, a drop by the lens).
uniform float width = 0.009;
uniform float min_pixels = 1.6;
uniform vec2 near_fade = vec2(0.8, 3.0);
// A splash's size (m) on decks and ground (on the water it is smaller), and where it fades out (m).
uniform float splash_size = 0.24;
uniform vec2 splash_fade = vec2(5.0, 12.0);

varying vec2 local;
varying float fade;
varying vec4 drop;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec2 corner = vec2(UV.x - 0.5, 0.5 - UV.y);
	vec3 to_eye = CAMERA_POSITION_WORLD - centre;
	float dist = max(length(to_eye), 0.01);
	vec3 eye_dir = to_eye / dist;
	// How many metres a pixel covers at this distance.
	float pixel = dist * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	local = corner * 2.0;
	drop = INSTANCE_CUSTOM;
	if (!splash) {
		vec3 axis = MODEL_MATRIX[1].xyz;
		// Seen end on (a drop falling toward the eye) the cross product vanishes: any side will do.
		vec3 across = cross(normalize(axis), eye_dir);
		vec3 side = dot(across, across) > 1e-6 ? normalize(across) : normalize(cross(vec3(1.0, 0.0, 0.0), eye_dir) + vec3(0.0, 0.0, 1e-3));
		float w = max(width, pixel * min_pixels);
		fade = width / w * smoothstep(near_fade.x, near_fade.y, dist) * COLOR.a;
		VERTEX = COLOR.a > 0.5 ? centre + axis * corner.y + side * w * corner.x : centre;
	} else {
		vec3 level = cross(vec3(0.0, 1.0, 0.0), eye_dir);
		vec3 right = dot(level, level) > 1e-6 ? normalize(level) : vec3(1.0, 0.0, 0.0);
		float size = splash_size * mix(0.7, 1.3, drop.z) * (drop.x > 0.5 ? 0.55 : 1.0);
		VERTEX = centre + right * corner.x * size + vec3(0.0, (corner.y + 0.5) * size * 0.8, 0.0);
		// Its droplets are a few hundredths of its size: gone before they are smaller than a pixel.
		fade = (1.0 - smoothstep(splash_fade.x, splash_fade.y, dist)) * (1.0 - smoothstep(size * 0.012, size * 0.03, pixel));
	}
	NORMAL = eye_dir;
}

void fragment() {
	ALBEDO = water_color * gather;
	if (!splash) {
		float across = 1.0 - abs(local.x);
		float along = 1.0 - smoothstep(0.5, 1.0, abs(local.y));
		ALPHA = opacity * fade * across * along;
	} else {
		// The crown: droplets thrown up and out on arcs from the strike (q: across, up; the strike at 0, 0), over the
		// splash's life (drop.y, 0 to 1); a thin sheet at its foot at first.
		vec2 q = vec2(local.x * 0.5, (local.y + 1.0) * 0.5);
		float t = drop.y;
		float shape = 0.0;
		for (int k = 0; k < 6; k++) {
			float h = fract(sin(float(k) * 12.9898 + drop.z * 78.233) * 43758.5453);
			float spread = mix(-1.0, 1.0, (float(k) + 0.2 + h * 0.6) / 6.0);
			vec2 at = vec2(spread * 0.42 * t, (1.3 + 0.6 * h) * t - 2.0 * t * t);
			float r = 0.04 * (1.0 - 0.45 * t);
			shape = max(shape, 1.0 - smoothstep(r * 0.4, r, length(q - at)));
		}
		float sheet = (1.0 - smoothstep(0.0, 0.3, t)) * (1.0 - smoothstep(0.0, 0.05, q.y)) * (1.0 - smoothstep(0.08, 0.26, abs(q.x)));
		shape = max(shape, sheet * 0.7);
		ALPHA = opacity * 1.6 * fade * shape * (1.0 - t * t);
	}
}

void light() {
	// Water scatters forward: a light behind the drop, shining toward the eye, makes it glint.
	float through = pow(max(dot(-LIGHT, VIEW), 0.0), 6.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.15 + 2.2 * through) / PI;
}
