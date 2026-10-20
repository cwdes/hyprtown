shader_type spatial;
// A furnished pavilion's glazing (scripts/nordic/interiors/interior_kit.gd dress_shell(); LOOK_PLAYBOOK action 8): thin,
// nearly clear glass that reflects the sky and what stands round it (the outside reflection probes,
// scripts/nordic/probes.gd) by Fresnel, takes no direct highlight from a light (specular_disabled: the overcast sun
// on a pane that smooth is a broad white disc), and, seen from outside, glows with the lit room behind it. In every
// reference the windows are the brightest warm things in the frame, even along a facade seen at a grazing angle, where
// a real room's light is caught in the glass and the frames and the room itself is hidden: here the glow (`glow`, the
// light's `rooms` "glass" share, scripts/nordic/light.gd) is faint face-on, where the room shows through, and gathers
// toward grazing, where the pane also grows more opaque (`grazing_cover`) so the dark side walls seen edge-on through it
// don't read as dark glass. A little brighter toward the top of a pane, where the ceiling's light strips are.
// Which side is outside: the building's origin (the glass mesh sits at the model's origin, assets/nordic/buildings/
// README.md: the centre of the footprint at floor level) is inside; a pane seen from the side away from it is seen from
// outside. From inside a room the glass is plain.
// Rain on the glass (docs/research/case_studies_life.md action 6, "the Ex Machina shot"; scripts/nordic/weather.gd):
// while it rains, drops gather on the panes the weather reaches (the rain map, scripts/nordic/rain_map.gd: a pane under
// a deep roof gets few), each landing, sitting a few seconds and giving way to the next, and now and then one runs
// down the pane on a wandering line, a wet trail of beads behind it. Seen from inside a drop is a little lens: the sky
// turned upside down in it (bright below, dark above) with a dark rim, the room's light behind you in its edge; from
// outside, fainter. After the rain the drops thin out as the world dries (nordic_weather.y). Every drop and trail is
// kept at least a pixel or so wide and fainter by as much, so the glass never sparkles as you walk.
// It receives no shadows (shadows_disabled; DECISIONS 124): its own lit colour is a few hundredths of the picture
// behind it, so the sun's shadow on it changes no pixel by more than two levels of 255, while every glass pixel paid the
// sun's soft filter (Ultra's soft-ultra PCSS: 32 taps to find the penumbra and 32 to filter it), up to 2 ms of GPU in
// the views through the lodge's glass.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_disabled, shadows_disabled;

#include "res://shaders/nordic_weather.gdshaderinc"

uniform vec4 glass_color : source_color = vec4(0.17, 0.227, 0.243, 0.12);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.03;
uniform vec3 glow_color : source_color = vec3(1.0, 0.66, 0.38);
uniform float glow = 0.0;
// A building's own gain on the light's glow (the cliff house's window, the world's landmark, reads from across the
// islands: art_direction.md action 5).
uniform float glow_gain = 1.0;
// The home's agent at work (scripts/nordic/door_signs.gd, from the records): the room's glow raised and carried face-on
// too, so a working home reads warm from across the water; 0 idle.
uniform float work_glow = 0.0;
// How much of the glow shows face-on (the rest gathers toward grazing).
uniform float face_on = 0.15;
// How opaque the pane grows at a grazing angle (0: as clear as face-on).
uniform float grazing_cover = 0.55;
// The height of the room's middle above the floor (m), and the pane's top (for the gradient).
uniform float room_height = 1.5;
uniform float pane_top = 3.4;

// The rain: what keeps it off a pane (scripts/nordic/rain_map.gd hands these over), which way it blows in, the sky a
// drop shows from inside (the light's: scripts/nordic/light.gd), and how much of the view a drop takes.
uniform sampler2D rain_map : filter_linear, repeat_disable;
uniform vec4 rain_rect = vec4(0.0);
uniform vec2 rain_slant = vec2(0.22, -0.22);
uniform vec3 drop_sky : source_color = vec3(0.72, 0.76, 0.8);
uniform float drop_cover = 0.6;

varying vec3 world_position;
varying vec3 room_centre;

vec3 glass_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yxx) * q.zyx);
}

// The highest thing over (x, z) (m), as nordic_wet.gdshader reads it; far below anything without the map.
float glass_shelter(vec2 p) {
	vec2 uv = (p - rain_rect.xy) / rain_rect.zw;
	if (rain_rect.z <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return -1000.0;
	}
	return texture(rain_map, uv).r * 100.0;
}

// Drops sitting on the pane at `q` (m: along the pane, up), one a `cell` at most, each there while `amount` is above
// its draw, landing, sitting and giving way over its own few seconds: xy its slope (out from its middle, a share of
// its radius), z how much of it covers this point, w how far down it the point is (-1 top .. 1 bottom).
vec4 glass_drops(vec2 q, float cell, float amount, float t, float pixel, float seed) {
	vec2 g = q / cell;
	vec2 id = floor(g);
	vec3 h = glass_hash(id + seed);
	float period = 3.0 + 7.0 * h.x;
	float cycle = t / period + h.y;
	vec3 e = glass_hash(id + floor(cycle) * 1.37 + seed * 3.1);
	if (e.z > amount) {
		return vec4(0.0);
	}
	float life = fract(cycle);
	float radius = (0.16 + 0.2 * e.x) * smoothstep(0.0, 0.04, life) * (1.0 - smoothstep(0.85, 1.0, life));
	vec2 d = (fract(g) - 0.5 - (e.xy - 0.5) * 0.5) / max(radius, 1e-3);
	d.y *= 1.12;
	float rr = dot(d, d);
	// A drop under a pixel or two across is drawn as its share of the pixels it falls in, not as a speck.
	float size = radius * cell / pixel;
	float edge = clamp(1.0 / max(size, 1e-3), 0.05, 1.0);
	float cover = (1.0 - smoothstep(1.0 - edge, 1.0, rr)) * min(size * size * 0.6, 1.0);
	return vec4(d * cover, cover, clamp(-d.y, -1.0, 1.0) * cover);
}

// Drops running down the pane: one in a column `width` wide now and then (while `amount` is above its draw), sliding
// down at its own pace with stops and starts, wandering a little side to side, a trail of beads above it.
vec4 glass_runs(vec2 q, float width, float amount, float t, float pixel, float top) {
	float column = floor(q.x / width);
	vec3 h = glass_hash(vec2(column, 7.31));
	if (h.z > amount) {
		return vec4(0.0);
	}
	float speed = 0.05 + 0.2 * h.y;
	float span = 4.0 + 5.0 * h.x;
	float cycle = t * speed / span + h.z * 3.7;
	// Stick and slip: most of each stretch is slow, then it slides.
	float stretch = fract(cycle * 6.0);
	float slide = (floor(cycle * 6.0) + stretch * stretch * (3.0 - 2.0 * stretch)) / 6.0;
	float head = top - fract(slide) * span;
	float path = (column + 0.5 + (h.y - 0.5) * 0.4) * width + 0.006 * sin(q.y * 9.0 + h.x * 6.3) + 0.0025 * sin(q.y * 31.0 + h.y * 4.0);
	float dx = q.x - path;
	float above = q.y - head;
	vec2 d = vec2(dx / 0.0032, above / 0.0042);
	float rr = dot(d, d);
	float size = 0.0032 / pixel;
	float cover = (1.0 - smoothstep(0.55, 1.0, rr)) * min(size * size * 0.8, 1.0);
	// The trail: a thin wet line of beads above the head, fading over half a metre, at least a pixel wide.
	float line = max(0.0009, pixel * 0.9);
	float trail = step(0.0, above) * (1.0 - smoothstep(0.0, 0.5, above)) * (1.0 - smoothstep(line * 0.5, line, abs(dx)))
		* (0.0009 / line) * (0.55 + 0.45 * step(0.45, fract(above * 37.0 + h.x)));
	float total = max(cover, trail * 0.6);
	return vec4(vec2(d.x, d.y) * cover * 0.5, total, clamp(-d.y, -1.0, 1.0) * cover);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	room_centre = (MODEL_MATRIX * vec4(0.0, room_height, 0.0, 1.0)).xyz;
}

void fragment() {
	vec3 face = normalize(cross(dFdx(world_position), dFdy(world_position)));
	vec3 to_camera = CAMERA_POSITION_WORLD - world_position;
	// Outside: the camera and the room's middle on opposite sides of the pane.
	float outside = dot(face, world_position - room_centre) * dot(face, to_camera) > 0.0 ? 1.0 : 0.0;
	float facing = abs(dot(normalize(to_camera), face));
	float grazing = 1.0 - facing;
	float local_height = clamp((world_position.y - (room_centre.y - room_height)) / pane_top, 0.0, 1.0);
	float level = (glow * glow_gain * (face_on + (1.0 - face_on) * grazing * grazing) + work_glow * (0.12 + 0.88 * grazing))
		* outside * (0.75 + 0.5 * local_height);
	float cover = grazing_cover * outside * min(glow, 1.0) * grazing * grazing * grazing;
	ALPHA = clamp(glass_color.a + (1.0 - glass_color.a) * min(cover, 1.0), 0.0, 1.0);
	ALBEDO = glass_color.rgb;
	ROUGHNESS = roughness_value;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	// Rain on the pane: on its outside face, upright panes only, as much as the rain reaches it.
	vec3 out_normal = face * sign(dot(face, world_position - room_centre));
	vec2 along = normalize(vec2(-out_normal.z, out_normal.x) + vec2(1e-5, 0.0));
	vec2 q = vec2(dot(world_position.xz, along), world_position.y);
	float pixel = max(length(fwidth(q)), 1e-5);
	float raining = nordic_weather.x;
	float lingering = clamp(nordic_weather.y, 0.0, 1.0) * 0.3;
	vec3 drop_light = vec3(0.0);
	float drop_alpha = 0.0;
	if (raining + lingering > 0.005) {
		vec2 out_xz = world_position.xz + out_normal.xz * 0.9 - rain_slant * 1.5;
		float open = 1.0 - smoothstep(0.1, 0.6, glass_shelter(out_xz) - world_position.y);
		float upright = 1.0 - smoothstep(0.3, 0.6, abs(out_normal.y));
		float reach = mix(0.25, 1.0, open) * upright;
		float sitting = clamp(raining * 0.85 + lingering, 0.0, 1.0) * reach;
		vec4 small = glass_drops(q, 0.018, sitting, nordic_time, pixel, 0.0);
		vec4 large = glass_drops(q + vec2(0.37, 0.11), 0.042, sitting * 0.55, nordic_time * 0.8, pixel, 11.0);
		vec4 run = glass_runs(q, 0.07, raining * 0.35 * reach, nordic_time, pixel, room_centre.y - room_height + pane_top + 0.6);
		vec4 drop = large.z > small.z ? large : small;
		drop = run.z > drop.z ? run : drop;
		float m = clamp(drop.z, 0.0, 1.0);
		if (m > 0.001) {
			// A little lens: the sky (bright) in its lower part, the ground (dark) in its upper, a dark rim; the room's
			// light along its edge, seen from inside.
			float rim = smoothstep(0.35, 1.0, dot(drop.xy, drop.xy) / max(m * m, 1e-4));
			float sky_side = smoothstep(-0.2, 0.7, drop.w / max(m, 1e-3));
			vec3 lens = drop_sky * nordic_sky_dim() * (0.12 + 0.88 * smoothstep(0.15, 0.95, sky_side)) * (1.0 - 0.8 * rim);
			drop_light = lens;
			drop_alpha = m * drop_cover * mix(1.0, 0.45, outside);
			vec3 tilt = vec3(along.x, 0.0, along.y) * drop.x + vec3(0.0, 1.0, 0.0) * drop.y;
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(tilt, 0.0)).xyz * 0.5 * m);
		}
	}
	ALPHA = clamp(ALPHA + (1.0 - ALPHA) * drop_alpha, 0.0, 1.0);
	ALBEDO = mix(ALBEDO, vec3(0.02), drop_alpha);
	// Blending scales what the pane draws by its alpha: the glow (and a drop's light) is what it adds to the picture
	// behind it.
	EMISSION = (glow_color * level + drop_light * drop_alpha) / ALPHA;
}
