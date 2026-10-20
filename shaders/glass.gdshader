shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

// Liquid glass for a floating 2D surface (inspired by Apple's material, not its implementation): a slab of
// clear, slightly frosted glass with a rounded bevel. Drawn on a ColorRect that is the panel grown by `margin`
// on every side (room for the shadow), placed just before the panel (scripts/glass_surface.gd). It reads the
// world copied once by the interface's BackBufferCopy, so glass never blurs other glass. Forward+ builds that
// copy's mip chain with a Gaussian per level, so a wide frost costs five taps.
//
// What it draws, inside out:
// - the world behind, frosted (a mip level and five taps) and lensed: across the bevel, a quarter-circle edge
//   bends the sample inwards, most at the rim, so the world magnifies and curves at the glass's edge; the colour
//   channels bend by slightly different amounts there (a faint chromatic edge);
// - a cool tint that keeps light text readable: per pixel, at least as much as brings the glass under
//   `max_luma` (sRGB-encoded luma; 0.24, with the sheen on top, keeps text at 8:1 or better and secondary text at
//   4.5:1 or better over anything, on a card fill too), and more over
//   a bright world, judged once per panel so the tint is steady across it;
// - light from the scene (`light_dir`, `light_color`, set from the world's sun by scripts/interface.gd): a
//   specular rim brightest where the edge faces the light, a weaker one on the far edge (light passing through
//   the slab), light gathered inside the bevel, the far bevel a touch darker (the slab's thickness) and a soft
//   sheen towards the light;
// - a depth shadow in two layers: a tight contact shadow and a wide, soft one below.
// Solid (reduced transparency) draws an opaque surface with a hairline and the same shadow.
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform vec2 surface_size = vec2(640.0, 868.0);  // the whole ColorRect in canvas px; the panel is surface_size - 2 * margin
uniform float margin = 48.0;                       // canvas px around the panel; keep >= shadow_offset + shadow_soft + 2
uniform float corner_radius = 28.0;                // canvas px; a capsule is any radius >= half its height
uniform float blur = 10.0;                         // canvas px: log2 of it is the mip level the frost reads (each level is itself blurred)
uniform vec3 tint : source_color = vec3(0.047, 0.063, 0.078); // #0c1014, a cool slate
uniform vec3 solid : source_color = vec3(0.090, 0.106, 0.122); // #171b1f, Solid's surface
uniform vec2 tint_alpha = vec2(0.22, 0.50);        // over a dark world .. over a bright one (capsules: 0.30, 0.58)
uniform float max_luma = 0.24;                     // the contrast floor: the tinted glass is never brighter than this
uniform float saturation = 0.78;                   // of the frosted world
uniform float flatten = 0.35;                      // under the text, the frost leans this far to the panel's mean colour
uniform float bezel = 24.0;                        // width of the lensing bevel, canvas px (text keeps 20 in, past its clear part)
uniform float refraction = 20.0;                   // largest sample offset at the rim, canvas px (28 when expanded)
uniform float dispersion = 0.22;                   // colour split across the bevel, as a fraction of the offset
uniform float edge_clear = 0.7;                    // how much the frost thins at the rim (0: frosted to the edge)
uniform float thickness = 3.0;                     // canvas px between the rim and the far face's line
uniform vec2 light_dir = vec2(-0.55, -0.83);       // screen space (y down), towards the light
uniform vec3 light_color : source_color = vec3(1.0, 0.98, 0.95);
uniform float rim_strength = 1.0;
uniform float shadow_alpha = 0.20;                 // the wide shadow
uniform float shadow_offset = 12.0;                // canvas px
uniform float shadow_soft = 32.0;                  // canvas px
uniform float contact_alpha = 0.22;                // the contact shadow, 2 px down and 6 px soft
uniform float materialize = 1.0;                   // 0..1: the glass condenses out of the world as it opens
uniform bool reduced_transparency = false;         // Solid: opaque, for Reduce Transparency
uniform bool high_contrast = false;                // Increase Contrast: a bright hairline

float sd_round_rect(vec2 p, vec2 h, float r) {
	vec2 q = abs(p) - h + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// Five taps spread around a mip level hide the bilinear upsampling of the low mips.
vec3 frost(vec2 uv, vec2 texel, float lod) {
	vec2 o = texel * exp2(lod) * 0.7;
	vec3 c = textureLod(screen_tex, uv, lod).rgb * 0.4;
	c += textureLod(screen_tex, uv + vec2(o.x, o.y * 0.4), lod).rgb * 0.15;
	c += textureLod(screen_tex, uv + vec2(-o.x * 0.4, o.y), lod).rgb * 0.15;
	c += textureLod(screen_tex, uv + vec2(-o.x, -o.y * 0.4), lod).rgb * 0.15;
	c += textureLod(screen_tex, uv + vec2(o.x * 0.4, -o.y), lod).rgb * 0.15;
	return c;
}

void fragment() {
	float fade = COLOR.a;                              // the ColorRect's own modulate: plain fades
	vec2 p = (UV - 0.5) * surface_size;                // canvas px from the panel centre
	float px = abs(dFdx(p.x)) + 1e-5;                  // canvas px per screen pixel (0.5 on Retina)
	vec2 to_uv = SCREEN_PIXEL_SIZE / px;               // canvas px -> screen UV
	vec2 h = max(surface_size * 0.5 - vec2(margin), vec2(1.0));
	float r = min(corner_radius, min(h.x, h.y));
	float d = sd_round_rect(p, h, r);                  // < 0 inside
	float cover = clamp(0.5 - d / px, 0.0, 1.0);
	// The hairline just inside the edge, shared by every mode.
	float t = (d + 0.9) / 0.8;
	float line = exp(-t * t);
	vec2 l = normalize(light_dir);

	vec3 glass = vec3(0.0);
	if (reduced_transparency) {
		// Solid: an opaque surface with a hairline lit on the side facing the light; nothing of the world shows.
		glass = solid + light_color * line * 0.14;
	} else if (cover > 0.0) {
		vec2 e = vec2(0.5, 0.0);
		vec2 n = normalize(vec2(sd_round_rect(p + e.xy, h, r) - sd_round_rect(p - e.xy, h, r),
				sd_round_rect(p + e.yx, h, r) - sd_round_rect(p - e.yx, h, r)) + 1e-5);
		// One brightness estimate per panel (five taps at a coarse mip), so the tint is steady across it.
		// It leans towards the brightest tap: a window only partly over bright sky still reads there.
		vec2 centre = SCREEN_UV - p * to_uv;
		vec2 q = h * 0.5 * to_uv;
		vec3 c0 = textureLod(screen_tex, centre, 6.0).rgb;
		vec3 c1 = textureLod(screen_tex, centre + q, 6.0).rgb;
		vec3 c2 = textureLod(screen_tex, centre - q, 6.0).rgb;
		vec3 c3 = textureLod(screen_tex, centre + vec2(q.x, -q.y), 6.0).rgb;
		vec3 c4 = textureLod(screen_tex, centre + vec2(-q.x, q.y), 6.0).rgb;
		float t0 = luma(c0);
		float t1 = luma(c1);
		float t2 = luma(c2);
		float t3 = luma(c3);
		float t4 = luma(c4);
		float bright = mix((t0 + t1 + t2 + t3 + t4) * 0.2, max(max(max(t0, t1), max(t2, t3)), t4), 0.5);
		vec3 mean = (c0 + c1 + c2 + c3 + c4) * 0.2;
		// The bevel: 0 at the rim, 1 where the flat top starts. A quarter-circle profile, so the bend is
		// strongest right at the edge and fades quickly inwards, like the rounded edge of a thick slab.
		float bz = min(bezel, min(h.x, h.y) * 0.5);
		float x = clamp(-d / bz, 0.0, 1.0);
		float edge = 1.0 - x;
		float curve = 1.0 - sqrt(max(1.0 - edge * edge, 0.0));
		float bend = refraction * mix(edge * edge, curve, 0.6) * materialize;
		// Across the bevel the frost thins towards the rim, so the lensed world reads there as through the edge of a
		// lens (the flat top stays frosted under the text).
		float lod = log2(max(blur / px, 1.0)) * (1.0 - edge_clear * smoothstep(0.15, 0.6, edge)) * materialize;
		vec2 offset = n * bend * to_uv;
		vec3 world = frost(SCREEN_UV - offset, SCREEN_PIXEL_SIZE, lod);
		if (x < 1.0 && dispersion > 0.0) {
			// The chromatic edge: red bends a little more, blue a little less (one tap each, at the same frost).
			float r_shift = textureLod(screen_tex, SCREEN_UV - offset * (1.0 + dispersion), lod).r;
			float b_shift = textureLod(screen_tex, SCREEN_UV - offset * (1.0 - dispersion), lod).b;
			float k = edge * edge;
			world.r = mix(world.r, r_shift, k);
			world.b = mix(world.b, b_shift, k);
		}
		// Under the text the frost leans towards the panel's mean colour, so dark shapes behind (a stand of trees) read
		// as an even, clean frost rather than smudges; the bevel keeps the lensed world as it is.
		world = mix(world, mean, flatten * x * materialize);
		world = mix(vec3(luma(world)), world, saturation);
		// Legibility. The panel's tint follows how bright the world behind it is; then, per pixel, at least
		// enough tint to bring this spot under max_luma, so light text keeps its contrast over a bright patch.
		// Text keeps clear of the outer half of the bevel (the panel's padding is 16 to 20 px), so there the rim
		// shows the lensed world almost untinted: the clear, bent edge is what reads as glass.
		float a = mix(tint_alpha.x, tint_alpha.y, smoothstep(0.20, 0.75, bright)) * (1.0 - 0.7 * edge * edge);
		float lw = luma(world);
		float lt = luma(tint);
		float floor_a = clamp((lw - max_luma) / max(lw - lt, 1e-3), 0.0, 1.0);
		a = max(a, floor_a * (1.0 - smoothstep(0.5, 1.0, edge))) * materialize;
		glass = mix(world, tint, a);
		// Light. Facing: how squarely the edge here faces the scene's light.
		float facing = max(dot(n, l), 0.0);
		float away = max(dot(n, -l), 0.0);
		float spec = line * (0.12 + 0.62 * facing * facing + 0.26 * away * away * away) * rim_strength;
		// The slab's far face: a fainter second line a little inside the rim on the lit side, so the edge has depth.
		float tf = (d + thickness) / 1.1;
		spec += exp(-tf * tf) * (0.03 + 0.16 * facing * facing) * rim_strength;
		// Light gathered inside the bevel, brighter on the lit side; the far bevel a touch darker (thickness).
		float inner = edge * edge * (0.03 + 0.09 * facing * facing);
		float shade = edge * edge * away * 0.05;
		// A soft sheen across the top towards the light (the slab catching it), restrained.
		vec2 rel = p / h;
		float sheen = 0.035 * smoothstep(-0.2, 1.2, dot(rel, l));
		glass += light_color * (spec + inner + sheen) * materialize;
		glass *= 1.0 - shade * materialize;
		// Grain against banding in the smooth frost.
		glass += (fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) * (1.5 / 255.0);
	}
	if (high_contrast) {
		glass = mix(glass, vec3(0.92), line * 0.6);
	}

	// Depth: a tight contact shadow and a wide soft one, both below the panel.
	float s_wide = sd_round_rect(p - vec2(0.0, shadow_offset), h, r);
	float s_contact = sd_round_rect(p - vec2(0.0, 2.0), h, r);
	float shadow = shadow_alpha * (1.0 - smoothstep(-0.5 * shadow_soft, shadow_soft, s_wide));
	shadow += contact_alpha * (1.0 - smoothstep(-2.0, 6.0, s_contact));
	shadow = min(shadow, 0.5) * materialize;
	float alpha = cover + shadow * (1.0 - cover);
	// Solid glass has no lensing to build up, so it appears with a fade instead.
	float appear = reduced_transparency ? materialize : 1.0;
	COLOR = vec4(glass * cover, alpha) * fade * appear; // premultiplied
}
