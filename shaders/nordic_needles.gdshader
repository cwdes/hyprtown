shader_type spatial;
// The Nordic forest's needles and leaves (scripts/nordic/forest.gd): alpha-tested cards from the flora's own atlases
// (assets/nordic/flora/textures/, made in Blender by tools/blender/flora/), on Scots pine, Norway spruce, juniper,
// heather, crowberry, fern, grass and moss. The models' vertex colours (assets/nordic/flora/README.md): r occlusion
// inside the crown, g wind weight, b a per-card random number; the instance's custom data: x colour variation,
// y level-of-detail dither, z thinning threshold, w dryness (exposed trees and plants are yellower).
// Normals are the crown's soft ones on both faces of a card, so a crown shades as one volume, with the atlas's own
// needle normals over them so each spray catches the light needle by needle; light comes through the thin needles at
// a crown's edge (BACKLIGHT) as it does in the references against the overcast sky, while its inside stays dark.
// Heather's flowers (the atlas's mauve) are muted and, on a share of the plants, faded to rust, as in autumn.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_flora.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable, hint_default_white;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.0;
uniform vec2 normal_mips = vec2(100.0, 101.0);
uniform vec3 tint : source_color = vec3(1.0);
// The far end of the per-instance and per-card colour range, and the colour of a dry, exposed one.
uniform vec3 variation : source_color = vec3(0.86, 0.92, 0.8);
uniform vec3 dry_tint : source_color = vec3(1.12, 0.98, 0.72);
// How much brighter or darker one card is than the next (its own random number), so a crown's sprays don't read as
// copies of one another.
uniform float card_contrast : hint_range(0.0, 1.0) = 0.0;
uniform float occlusion_strength : hint_range(0.0, 1.0) = 0.75;
// How dark a crown's inside gets beyond the occlusion's own (its power: 1 is the models' occlusion as it is).
uniform float occlusion_power : hint_range(0.5, 3.0) = 1.0;
uniform float translucency : hint_range(0.0, 1.0) = 0.3;
// The sky's light coming through the needles at a crown's edge, seen against the sky (most from below, a little from
// the side): a crown looked up at is green and lit through, not a flat black cut-out. The light sets it for each mood
// (scripts/nordic/light.gd through Forest.tune); `sky_through` is how much of it each atlas lets through.
uniform vec3 sky_transmission : source_color = vec3(0.8, 0.82, 0.82);
uniform float sky_through : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.5;
uniform float mip_alpha : hint_range(0.0, 1.0) = 0.25;
// How much of a far card's alpha is drawn as coverage rather than cut (fragment()); 0 on the plants.
uniform float soft_alpha : hint_range(0.0, 1.0) = 0.0;
// From which mip level of the atlas to which the soft coverage takes over, and how much denser a tuft's middle is drawn.
uniform vec2 soft_mips = vec2(0.5, 2.0);
// ...and from which to which it gives way to the cut again: where a whole tuft is a pixel or two, its share is a
// haze of dots over the sky, and the cut is its true outline.
uniform vec2 soft_far = vec2(5.5, 7.0);
uniform float soft_density : hint_range(0.0, 1.0) = 1.0;
// Baking the far trees' impostors (tools/bake_impostors.gd): 1 draws the surface's own colour, 2 its normal in the
// world (0..1, made linear so the 8-bit sRGB picture stores it as is), 3 white (its coverage), as emission under no light.
uniform int capture = 0;
// A tuft's thin edge, where its mipmapped coverage falls off (single needles against the sky), lighter than its dense
// core: needles seen edge-on catch the light and let it through, so far off a tuft reads as a soft, lit fringe round
// a dark middle rather than a flat cut-out shape.
uniform float edge_light : hint_range(0.0, 1.0) = 0.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.82;
uniform float specular_value : hint_range(0.0, 1.0) = 0.3;
// Heather (flower_saturation under 1): its flowers (pixels bluer than they are green) keep that share of their colour
// under a tint, and on a share of the plants (by the instance's own random number, a little by the card's) have faded
// to `faded_flower`; its red-brown stems, and the rusty blend of flowers and leaves its mipmaps make far off, are
// greyed to a dull brown, so a drift reads purple-brown and olive rather than red.
uniform float flower_saturation : hint_range(0.0, 1.0) = 1.0;
uniform float stem_saturation : hint_range(0.0, 1.0) = 0.35;
uniform vec3 flower_tint : source_color = vec3(1.0);
uniform vec3 faded_flower : source_color = vec3(0.47, 0.36, 0.28);
uniform float faded_share : hint_range(0.0, 1.0) = 0.0;

// The ground's own colour at a plant's root (scripts/nordic/ground_map.gd, over `ground_rect`: x, z, width, depth):
// a plant's lower `ground_reach` metres take `ground_blend` of it, so its base is the colour of the rock or soil it grows
// from and the heath reads as one carpet with the ground (LOOK_PLAYBOOK action 12). Trees leave it at 0.
uniform sampler2D ground_map : source_color, filter_linear, repeat_disable, hint_default_black;
uniform vec4 ground_rect = vec4(0.0);
uniform float ground_blend : hint_range(0.0, 1.0) = 0.0;
uniform float ground_reach = 0.3;
// The contact shadow where a plant meets the ground (the grass-depth round): its lowest `contact_reach` metres darken
// toward 1 - `contact` at the root, per pixel (the models' occlusion is only per corner), so a tussock or a bush sits in
// the ground rather than standing on it. 0 on trees.
uniform float contact : hint_range(0.0, 1.0) = 0.0;
uniform float contact_reach = 0.12;

// A crown's lit and shade side (LOOK_PLAYBOOK action 17; Peterson & Lee's aggregate normals): under the overcast the
// crown shades as one volume toward the light's key direction (`crown_key`, the sun's side of the sky, from
// scripts/nordic/light.gd), its side away from it darker by `crown_shading`, its side toward it lighter, by how far out
// from the trunk a needle is; `crown_side` 1 on trees, 0 on plants.
uniform vec3 crown_key = vec3(0.0, 1.0, 0.0);
uniform float crown_shading : hint_range(0.0, 1.0) = 0.0;
uniform float crown_side : hint_range(0.0, 1.0) = 0.0;

varying float v_occlusion;
varying float v_side;
varying flat vec3 v_ground;
varying float v_low;
varying float v_above;
varying float v_variation;
varying float v_dry;
varying float v_card;
varying float v_instance;
// This level's cross-fade (flora_cross), the same over the whole instance.
varying flat vec2 v_cross;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float d = flora_distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	v_cross = flora_cross(d, INSTANCE_CUSTOM);
	float grow = flora_grow(d, INSTANCE_CUSTOM);
	v_occlusion = pow(COLOR.r, occlusion_power);
	v_variation = clamp(INSTANCE_CUSTOM.x * 0.65 + COLOR.b * 0.35, 0.0, 1.0);
	v_dry = INSTANCE_CUSTOM.w;
	v_card = COLOR.b;
	v_instance = INSTANCE_CUSTOM.x;
	v_side = 0.0;
	if (crown_side > 0.0 && crown_shading > 0.0) {
		vec2 out_from = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz - origin.xz;
		float reach = length(out_from);
		vec2 key = crown_key.xz;
		if (reach > 0.001 && length(key) > 0.001) {
			v_side = dot(out_from / reach, normalize(key)) * smoothstep(0.2, 2.2, reach) * crown_side * crown_shading;
		}
	}
	v_low = 0.0;
	v_ground = vec3(0.0);
	v_above = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - origin.y;
	if (ground_blend > 0.0 && ground_rect.z > 0.0) {
		v_ground = textureLod(ground_map, (origin.xz - ground_rect.xy) / ground_rect.zw, 0.0).rgb;
		v_low = (1.0 - smoothstep(0.0, ground_reach, v_above)) * ground_blend;
	}
	// A billboard (tools/blender/flora/geom.py Geo.billboard: a pine's tufts and sprigs): UV2 is its corner's offset
	// from its middle (metres; x + 8 on one that turns only about the vertical). It faces the camera square on (a
	// tuft is round from every side, so it never shows an edge), or turns about the vertical toward it (a sprig that
	// rises), at the tree's scale. Its normal stays the pad's round one; its needles' normals are the camera's own.
	if (UV2 != vec2(0.0)) {
		vec2 off = UV2;
		bool upright = off.x > 4.0;
		off.x -= upright ? 8.0 : 0.0;
		vec3 middle = VERTEX - vec3(off, 0.0);
		mat3 basis = mat3(MODEL_MATRIX);
		vec3 right = MAIN_CAM_INV_VIEW_MATRIX[0].xyz;
		vec3 up = MAIN_CAM_INV_VIEW_MATRIX[1].xyz;
		if (upright) {
			vec3 to_eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz - (MODEL_MATRIX * vec4(middle, 1.0)).xyz;
			right = normalize(cross(vec3(0.0, 1.0, 0.0), to_eye) + vec3(1e-5, 0.0, 0.0));
			up = vec3(0.0, 1.0, 0.0);
		}
		mat3 inv = inverse(basis);
		VERTEX = middle + inv * (right * (off.x * length(basis[0])) + up * (off.y * length(basis[1])));
		TANGENT = normalize(inv * right);
		BINORMAL = normalize(inv * up);
	}
	VERTEX = flora_limb(VERTEX, CUSTOM0, origin, mat3(MODEL_MATRIX), nordic_time);
	VERTEX += flora_wind(VERTEX, COLOR.g, origin, nordic_time);
	VERTEX += flora_lean(VERTEX, COLOR.g, origin, mat3(MODEL_MATRIX), nordic_time);
	VERTEX *= grow * flora_drawn(v_cross, grow);
}

void fragment() {
	vec4 sprite = texture(albedo_texture, UV);
	// Far off, the mipmaps average a card's needles into a thin haze that the cut-out would lose: raise the alpha with
	// the mip level, so a crown keeps its mass at a distance (one level of the atlas per doubling of distance).
	vec2 texels = UV * vec2(textureSize(albedo_texture, 0));
	float mip = max(0.0, 0.5 * log2(max(dot(dFdx(texels), dFdx(texels)), dot(dFdy(texels), dFdy(texels)))));
	float a = clamp(sprite.a * (1.0 + mip * mip_alpha), 0.0, 1.0);
	// Cross-fading with the next level: a pixel shows by a noise fixed to its texel of the atlas (and the instance).
	if (v_cross.x < 1.0 || v_cross.y > 0.0) {
		float n = flora_noise(vec3(floor(UV * 512.0), v_instance * 1013.0));
		a *= float(flora_shows(v_cross, n));
	}
	// The cut-out, by a threshold (ALPHA_SCISSOR_THRESHOLD), not alpha to coverage: Godot draws alpha-to-coverage
	// materials in the transparent pass, after the depth pre-pass and without it, so every card behind another was
	// shaded in full; under the old pines' crowns that pass cost 17 ms of a frame (DECISIONS 120). Ultra has no MSAA
	// for the coverage to share out anyway (its FSR 2 smooths the edges over frames; DECISIONS 113).
	// Far off (`soft_alpha`, from the second mip level on), a tree's needles are finer than a pixel and their alpha is
	// the share of the pixel they cover: drawn as that share of the pixels, not cut at a half, so a tuft's fringe is a
	// soft, see-through haze of needles against the sky rather than a hard, rounded outline (the mipmapped alpha's
	// iso-line, which reads as a lobed leaf). The threshold alternates between a quarter and three quarters in a
	// checkerboard fixed to the screen (an ordered dither, still in motion, which FSR 2's jittered frames blend); up
	// close the cut stays at `alpha_cut`. (A threshold drawn afresh every frame was tried under FSR 2: it doubled the
	// crowns' frame-to-frame grain for no gain in the still.) Where the needles crowd (a tuft's middle) the share is
	// raised toward whole (`soft_density`), so a tuft keeps a dense core inside its haze.
	float soft = soft_alpha * smoothstep(soft_mips.x, soft_mips.y, mip) * (1.0 - smoothstep(soft_far.x, soft_far.y, mip));
	float checker = float((int(FRAGCOORD.x) + int(FRAGCOORD.y)) & 1);
	float share = mix(a, smoothstep(0.1, 0.5, a), soft_density);
	ALPHA = a < 0.02 ? 0.0 : mix(a, share, soft);
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_cut, 0.25 + 0.5 * checker, soft);
	vec3 base = sprite.rgb * (1.0 + edge_light * (1.0 - smoothstep(0.35, 0.95, sprite.a)));
	if (flower_saturation < 1.0) {
		float grey = dot(base, vec3(0.2126, 0.7152, 0.0722));
		float flower = clamp((base.b - base.g) * 8.0, 0.0, 1.0);
		float rust = clamp((base.r - base.g) * 6.0, 0.0, 1.0) * (1.0 - flower);
		vec3 bloom = mix(vec3(grey), base, flower_saturation) * flower_tint;
		float faded = step(1.0 - faded_share, v_instance * 0.8 + v_card * 0.2);
		bloom = mix(bloom, faded_flower * grey * 3.0, faded);
		base = mix(base, bloom, flower);
		base = mix(base, mix(vec3(grey), base, stem_saturation), rust);
	}
	vec3 color = base * tint * mix(vec3(1.0), variation, v_variation) * mix(vec3(1.0), dry_tint, v_dry);
	color *= 1.0 + (v_card - 0.5) * card_contrast;
	color = mix(color, v_ground, v_low);
	color *= 1.0 + v_side;
	float occlusion = mix(1.0, v_occlusion, occlusion_strength);
	float root = 1.0;
	if (contact > 0.0) {
		root = 1.0 - contact * (1.0 - smoothstep(0.0, contact_reach, v_above));
	}
	ALBEDO = color * occlusion;
	// The contact shadow takes the sky's light at the root (ambient occlusion), not the colour, and never more than the
	// floor `contact` leaves: a low mat or a flopped dead blade lies in the ground's shade, not in a black hole.
	AO = max(mix(1.0, v_occlusion, 0.85) * root, 1.0 - contact - 0.15);
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	// Light through the needles: mostly at the crown's edge, where they are thin against the sky.
	BACKLIGHT = color * translucency * v_occlusion * v_occlusion;
	if (sky_through > 0.0) {
		float under = smoothstep(0.0, 0.75, -(INV_VIEW_MATRIX * vec4(VIEW, 0.0)).y);
		EMISSION = color * sky_transmission * sky_through * (0.15 + 0.85 * under) * v_occlusion * v_occlusion;
	}
	// The mesh normal is the crown's soft normal for both faces: undo the automatic flip on the back face.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	if (normal_strength > 0.0) {
		NORMAL_MAP = texture(normal_texture, UV).xyz;
		// The ground plants' rendered blades and leaves (the grass-depth round) give way to the clump's own normal as
		// their atlas shrinks toward a pixel (`normal_mips`, from which mip level to which): there a blade's fold is
		// finer than a pixel and its normal only sparkles. The trees keep theirs (the default is never reached).
		NORMAL_MAP_DEPTH = normal_strength * (1.0 - smoothstep(normal_mips.x, normal_mips.y, mip));
	}
	if (capture == 1) {
		EMISSION = ALBEDO;
		ALBEDO = vec3(0.0);
	} else if (capture == 3) {
		EMISSION = vec3(1.0);
		ALBEDO = vec3(0.0);
	} else if (capture == 2) {
		vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz) * 0.5 + 0.5;
		EMISSION = mix(n / 12.92, pow((n + 0.055) / 1.055, vec3(2.4)), step(0.04045, n));
		ALBEDO = vec3(0.0);
	}
}
