shader_type spatial;
// The Mason's map's trees as the forest's own impostors (assets/nordic/flora/impostors/, baked from each tree's LOD0
// by tools/bake_impostors.gd): one card per tree in one merged mesh per variant, each card facing the camera about its
// own tree's middle, showing the tree as drawn from the nearest of `frames` x `frames` directions over the sky's half
// (the four nearest blended), so a pine on the table is the world's own pine seen from wherever you lean. Per vertex:
// CUSTOM0 = the tree's middle in the mesh's frame (xyz) and its yaw (w); CUSTOM1 = its scale (x: the card's size as a
// multiple of `diameter`, already at the map's scale), its colour variation (y).
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_atlas : source_color, filter_linear_mipmap, repeat_disable, hint_default_transparent;
uniform sampler2D normal_atlas : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform float frames = 8.0;
// The baked sphere's diameter in the tree's own metres (the frame's extent); the card's size is diameter * CUSTOM1.x.
uniform float diameter = 16.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 variation : source_color = vec3(0.86, 0.92, 0.8);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.85;
uniform float specular_value : hint_range(0.0, 1.0) = 0.25;
uniform float translucency : hint_range(0.0, 1.0) = 0.2;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.45;

varying vec2 v_uv0;
varying vec2 v_uv1;
varying vec2 v_uv2;
varying vec2 v_uv3;
varying flat vec4 v_cells01;
varying flat vec4 v_cells23;
varying flat vec4 v_weights;
varying flat float v_yaw;
varying float v_variation;

vec2 hemi_encode(vec3 d) {
	vec2 p = d.xz / (abs(d.x) + abs(d.y) + abs(d.z));
	return vec2(p.x + p.y, p.x - p.y) * 0.5 + 0.5;
}

vec3 hemi_decode(vec2 g) {
	vec2 p = g * 2.0 - 1.0;
	vec2 q = vec2(p.x + p.y, p.x - p.y) * 0.5;
	return normalize(vec3(q.x, 1.0 - abs(q.x) - abs(q.y), q.y));
}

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

mat3 yaw_basis(float yaw) {
	float c = cos(yaw);
	float s = sin(yaw);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

void vertex() {
	vec3 middle = CUSTOM0.xyz;
	float yaw = CUSTOM0.w;
	float size = CUSTOM1.x;
	v_variation = CUSTOM1.y;
	v_yaw = yaw;
	mat3 model = mat3(MODEL_MATRIX);
	mat3 tree = yaw_basis(yaw);          // the tree's own frame (turned) to the mesh's frame
	mat3 tree_inv = transpose(tree);
	vec3 world_middle = (MODEL_MATRIX * vec4(middle, 1.0)).xyz;
	vec3 to_eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz - world_middle;
	vec3 eye = normalize(tree_inv * (inverse(model) * to_eye));
	eye = normalize(vec3(eye.x, max(eye.y, 0.0), eye.z));
	// The card faces the camera square on about the tree's middle; its corner in the tree's metres.
	vec2 corner = (UV - 0.5) * vec2(1.0, -1.0) * diameter;
	vec3 right_w = MAIN_CAM_INV_VIEW_MATRIX[0].xyz;
	vec3 up_w = MAIN_CAM_INV_VIEW_MATRIX[1].xyz;
	vec3 offset_mesh = inverse(model) * (right_w * corner.x + up_w * corner.y) * size;
	VERTEX = middle + offset_mesh;
	// The same corner in the tree's own frame and metres, for the frames' lookup.
	vec3 offset_tree = tree_inv * offset_mesh / size;
	vec2 g = hemi_encode(eye) * (frames - 1.0);
	vec2 cell = clamp(floor(g), vec2(0.0), vec2(frames - 2.0));
	vec2 t = clamp(g - cell, 0.0, 1.0);
	v_cells01 = vec4(cell, cell + vec2(1.0, 0.0));
	v_cells23 = vec4(cell + vec2(0.0, 1.0), cell + vec2(1.0, 1.0));
	v_weights = vec4((1.0 - t.x) * (1.0 - t.y), t.x * (1.0 - t.y), (1.0 - t.x) * t.y, t.x * t.y);
	v_uv0 = frame_uv(offset_tree, v_cells01.xy);
	v_uv1 = frame_uv(offset_tree, v_cells01.zw);
	v_uv2 = frame_uv(offset_tree, v_cells23.xy);
	v_uv3 = frame_uv(offset_tree, v_cells23.zw);
	NORMAL = normalize(inverse(model) * MAIN_CAM_INV_VIEW_MATRIX[2].xyz);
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
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ALBEDO = color * tint * mix(vec3(1.0), variation, v_variation * 0.65);
	// The baked normals are in the tree's own space: turned by its yaw into the mesh's, then the view's.
	vec3 n_mesh = yaw_basis(v_yaw) * n;
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(n_mesh, 0.0))).xyz);
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	BACKLIGHT = color * translucency;
}
