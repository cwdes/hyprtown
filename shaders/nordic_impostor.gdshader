shader_type spatial;
// The far forest (scripts/nordic/forest.gd, past TREE_LODS[1]): each tree is one card facing the camera that shows the
// tree itself as it was drawn from the nearest of `frames` x `frames` directions over the sky's half (a hemi-octahedral
// impostor, baked by tools/bake_impostors.gd from the tree's own LOD0 with the forest's own materials: its colour with
// its crown's occlusion in it, and its normals in the model's space), the four nearest blended, and lit here as the
// near trees are, so a far stand is the same species with the same lit tops and dark undersides and moves into the
// next level without a jump. The instance's custom data as in nordic_flora.gdshaderinc (x colour variation, y the
// level's dither).
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_flora.gdshaderinc"

uniform sampler2D albedo_atlas : source_color, filter_linear_mipmap, repeat_disable, hint_default_transparent;
uniform sampler2D normal_atlas : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform float frames = 8.0;
// The baked sphere: its middle (model space) and its diameter, the card's and every frame's size.
uniform vec3 centre = vec3(0.0, 8.0, 0.0);
uniform float diameter = 16.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 variation : source_color = vec3(0.86, 0.92, 0.8);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.8;
uniform float specular_value : hint_range(0.0, 1.0) = 0.3;
uniform float translucency : hint_range(0.0, 1.0) = 0.3;
uniform vec3 sky_transmission : source_color = vec3(0.8, 0.82, 0.82);
uniform float sky_through : hint_range(0.0, 1.0) = 0.0;
// As the near levels' soft coverage (nordic_needles.gdshader): far off, the alpha is the share of the pixel covered.
uniform float soft_alpha : hint_range(0.0, 1.0) = 1.0;
// Unused here; set on every forest material by the light (scripts/nordic/light.gd through Forest.tune).
uniform vec3 crown_key = vec3(0.0, 1.0, 0.0);
uniform float crown_shading : hint_range(0.0, 1.0) = 0.0;
uniform float crown_side : hint_range(0.0, 1.0) = 0.0;

varying flat vec2 v_cross;
varying float v_variation;
varying float v_instance;
// The card's point in each of the four frames (x, y 0..1 across it) and the frames' places in the atlas.
varying vec2 v_uv0;
varying vec2 v_uv1;
varying vec2 v_uv2;
varying vec2 v_uv3;
varying flat vec4 v_cells01;
varying flat vec4 v_cells23;
varying flat vec4 v_weights;

// The hemi-octahedral grid: a direction over the horizon to 0..1 across the grid, and back.
vec2 hemi_encode(vec3 d) {
	vec2 p = d.xz / (abs(d.x) + abs(d.y) + abs(d.z));
	return vec2(p.x + p.y, p.x - p.y) * 0.5 + 0.5;
}

vec3 hemi_decode(vec2 g) {
	vec2 p = g * 2.0 - 1.0;
	vec2 q = vec2(p.x + p.y, p.x - p.y) * 0.5;
	return normalize(vec3(q.x, 1.0 - abs(q.x) - abs(q.y), q.y));
}

// The frame's camera as the bake set it (Camera3D.look_at from the direction, up +Y, or -Z looking straight down).
void frame_axes(vec3 d, out vec3 right, out vec3 up) {
	vec3 ref = abs(d.y) > 0.999 ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	right = normalize(cross(ref, d));
	up = cross(d, right);
}

vec2 frame_uv(vec3 offset, vec2 cell) {
	vec3 d = hemi_decode(cell / (frames - 1.0));
	vec3 right;
	vec3 up;
	frame_axes(d, right, up);
	return vec2(dot(offset, right), -dot(offset, up)) / diameter + 0.5;
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float d = flora_distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	v_cross = flora_cross(d, INSTANCE_CUSTOM);
	v_variation = INSTANCE_CUSTOM.x;
	v_instance = INSTANCE_CUSTOM.x;
	mat3 basis = mat3(MODEL_MATRIX);
	mat3 inv = inverse(basis);
	vec3 world_centre = (MODEL_MATRIX * vec4(centre, 1.0)).xyz;
	vec3 eye = normalize(inv * (MAIN_CAM_INV_VIEW_MATRIX[3].xyz - world_centre));
	// Seen from below the horizon (the cliff's forest from the water), the horizon's frames.
	eye = normalize(vec3(eye.x, max(eye.y, 0.0), eye.z));
	// The card faces the camera square on; UV is its corner (0..1).
	vec2 corner = (UV - 0.5) * vec2(1.0, -1.0) * diameter;
	vec3 right_w = MAIN_CAM_INV_VIEW_MATRIX[0].xyz;
	vec3 up_w = MAIN_CAM_INV_VIEW_MATRIX[1].xyz;
	vec3 offset = inv * (right_w * corner.x * length(basis[0]) + up_w * corner.y * length(basis[1]));
	VERTEX = centre + offset;
	vec2 g = hemi_encode(eye) * (frames - 1.0);
	vec2 cell = clamp(floor(g), vec2(0.0), vec2(frames - 2.0));
	vec2 t = clamp(g - cell, 0.0, 1.0);
	v_cells01 = vec4(cell, cell + vec2(1.0, 0.0));
	v_cells23 = vec4(cell + vec2(0.0, 1.0), cell + vec2(1.0, 1.0));
	v_weights = vec4((1.0 - t.x) * (1.0 - t.y), t.x * (1.0 - t.y), (1.0 - t.x) * t.y, t.x * t.y);
	v_uv0 = frame_uv(offset, v_cells01.xy);
	v_uv1 = frame_uv(offset, v_cells01.zw);
	v_uv2 = frame_uv(offset, v_cells23.xy);
	v_uv3 = frame_uv(offset, v_cells23.zw);
	NORMAL = normalize(inv * (MAIN_CAM_INV_VIEW_MATRIX[2].xyz));
	VERTEX *= flora_drawn(v_cross, 1.0);
}

vec4 sample_frame(sampler2D atlas, vec2 uv, vec2 cell) {
	if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) {
		return vec4(0.0);
	}
	return texture(atlas, (cell + uv) / frames);
}

void fragment() {
	vec4 a0 = sample_frame(albedo_atlas, v_uv0, v_cells01.xy) * v_weights.x;
	vec4 a1 = sample_frame(albedo_atlas, v_uv1, v_cells01.zw) * v_weights.y;
	vec4 a2 = sample_frame(albedo_atlas, v_uv2, v_cells23.xy) * v_weights.z;
	vec4 a3 = sample_frame(albedo_atlas, v_uv3, v_cells23.zw) * v_weights.w;
	float a = a0.a + a1.a + a2.a + a3.a;
	vec3 color = (a0.rgb * a0.a + a1.rgb * a1.a + a2.rgb * a2.a + a3.rgb * a3.a) / max(a, 1e-4);
	vec3 n = sample_frame(normal_atlas, v_uv0, v_cells01.xy).rgb * a0.a + sample_frame(normal_atlas, v_uv1, v_cells01.zw).rgb * a1.a
		+ sample_frame(normal_atlas, v_uv2, v_cells23.xy).rgb * a2.a + sample_frame(normal_atlas, v_uv3, v_cells23.zw).rgb * a3.a;
	n = normalize(n / max(a, 1e-4) * 2.0 - 1.0);
	if (v_cross.x < 1.0 || v_cross.y > 0.0) {
		float noise = flora_noise(vec3(floor(UV * 256.0), v_instance * 1013.0));
		a *= float(flora_shows(v_cross, noise));
	}
	vec2 texels = UV * vec2(textureSize(albedo_atlas, 0)) / frames;
	float mip = max(0.0, 0.5 * log2(max(dot(dFdx(texels), dFdx(texels)), dot(dFdy(texels), dFdy(texels)))));
	float soft = soft_alpha * smoothstep(0.5, 2.0, mip);
	float checker = float((int(FRAGCOORD.x) + int(FRAGCOORD.y)) & 1);
	float share = smoothstep(0.1, 0.5, a);
	// As the near levels' cut (nordic_needles.gdshader): a threshold, dithered far off; no alpha to coverage.
	ALPHA = a < 0.03 ? 0.0 : mix(a, share, soft);
	ALPHA_SCISSOR_THRESHOLD = mix(0.5, 0.25 + 0.5 * checker, soft);
	color *= tint * mix(vec3(1.0), variation, v_variation * 0.65);
	ALBEDO = color;
	// The baked normals are in the model's space: to the view's.
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(n, 0.0))).xyz);
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	BACKLIGHT = color * translucency;
	if (sky_through > 0.0) {
		float under = smoothstep(0.0, 0.75, -(INV_VIEW_MATRIX * vec4(VIEW, 0.0)).y);
		EMISSION = color * sky_transmission * sky_through * (0.15 + 0.85 * under) * 0.8;
	}
}
