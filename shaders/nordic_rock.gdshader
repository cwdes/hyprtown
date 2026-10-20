shader_type spatial;
// The Nordic world's rock: the ground (scripts/nordic/terrain.gd), the fjord's wall (scripts/nordic/fjord.gd) and every
// loose rock (scripts/nordic/rocks.gd). Glacially polished pink-grey granite on the skerries, darker wet gneiss on the
// fjord's wall; moss in its cracks and on its ledges, lichen crusts on what is exposed, the shore's zones (black tar
// lichen in a matte band over the water, orange lichen in patches above it, weed under it), a pine-forest floor where
// soil gathers, gravel on the footpaths and scree at the wall's foot. Docs: docs/reference/nordic/round2/09_materials.jpg,
// docs/research/materials_vegetation.md (section 4) and DECISIONS 81, 95, 110, 117, 133 (the ground under the plants).
//
// Projected in world space, biplanar: only the two projections the surface faces most are sampled, which is what
// triplanar mostly shows at a third less cost. Where the drawn triangle turns well away from its smoothed normal (the
// risers of the sheet joints, a block's broken face) the projection follows the triangle, so the texture is never
// smeared down a sheer step. The photographed CC0 surfaces of assets/manifest.json, each at its real size: a granite's
// crystals (tiger_rock) for the grain, a fractured rock's cracks at a larger size, an aerial scan of a mossy cliff for
// the large blocks and moss seen from afar, lichened rock, and for the ground seen from above a pine-forest soil, pine
// needle litter, moss (ambientCG Moss001), granite gravel (ambientCG Gravel040, also the scree's grit). The top-down layers are hex
// tiled (Mikkelsen 2022: three samples on a hexagonal lattice, each hex turned and shifted at random, the weights
// sharpened by the samples' own brightness), so no tile repeats in a grid at any distance.
//
// The layers meet by their own heights (height-based blending, as terrain systems do): each layer's mask is raised by
// the photograph's own relief (its displacement map) and the higher wins within a few hundredths, so moss settles into
// the rock's cracks first, lichen crusts in their own speckled shapes, and the rock's bosses poke through the soil.
//
// Masks, baked per vertex: COLOR r crevices (moss; terrain.gd also darkens it where a rock, a wall or a deck meets the
// ground), g soil (more under the trees' crowns), b clearings and paths, a the cliff; UV x scree, y the falls' spray
// (or, negative, the shelter of a building's floor or deck overhead: dry, shaded ground, terrain.gd);
// UV2 x fallen needles under the trees, y the footpaths' gravel (terrain and loose rocks). The loose rocks (`loose_rock`,
// scripts/nordic/rocks.gd) are drawn differently: their UV is their own cell of the baked atlas
// (tools/blender/rocks/rocks.py: a tangent-space normal map, and occlusion, curvature and cavity), the granite's tiled
// grain laid over it as detail; their COLOR a is the falls' spray (their share of the cliff's macro is fixed). Soil,
// gravel and scree are only sampled where their masks are (coherent branches).
// Trilinear, not anisotropic: several maps under 16x anisotropy (Ultra's) cost about twice the rest of the frame
// at 2560 by 1440 on the RX 9070 XT.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// The weather (scripts/nordic/weather.gd) soaks the rock further while it rains; it dries slowly after.
#include "res://shaders/nordic_weather.gdshaderinc"

// The granite: its crystals (colour, relief, roughness, height) and a fractured rock's larger cracks.
uniform sampler2D grain_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain_arm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_arm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D macro_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D lichen_albedo : source_color, filter_linear_mipmap, repeat_enable;
// The ground, seen from above: forest soil, pine litter, moss, gravel, scree.
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D litter_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D litter_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D litter_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D floor_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D floor_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D floor_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_height : hint_default_white, filter_linear_mipmap, repeat_enable;
// Where the plants and the scree's stones sit in the ground (scripts/nordic/ground_contact.gd, seen from above): the
// cover map over `cover_rect` (x, z, width, depth): r the plants' shade at their roots, g the heath's carpet, b
// heather's share of it; the scree map over `scree_rect`: r the shade at the scree's stones' feet. Without them (a
// material the bake never gave them) nothing changes.
uniform sampler2D cover_map : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 cover_rect = vec4(0.0);
uniform sampler2D scree_map : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 scree_rect = vec4(0.0);
// A seamless noise (scripts/nordic/materials.gd): r and g large and small blotches, for colour and masks.
uniform sampler2D blotches : hint_default_white, filter_linear_mipmap, repeat_enable;
// The loose rocks' baked atlas (tools/blender/rocks/rocks.py): their own normal map, and r occlusion, g curvature (0.5
// flat), b cavity.
uniform sampler2D atlas_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D atlas_ao : hint_default_white, filter_linear_mipmap, repeat_disable;
// The atlas normal map's green channel's sense (1: OpenGL, as Blender bakes it; -1 flips it) and its strength.
uniform float atlas_green = 1.0;
uniform float atlas_strength = 1.0;

// Tiles per metre: each photograph at its real size (Poly Haven's and ambientCG's), within a fifth.
uniform float grain_scale = 0.8;         // tiger_rock (2.55 m) drawn at 1.25 m: a medium-grained granite's crystals
uniform float rock_scale = 0.37;         // the fractured rock (dark_rock_02, 2 m): the wall's grain and cracks
uniform float rock_scale_large = 0.11;   // the same cracks, much larger than life, everywhere
uniform float macro_scale = 0.034;       // the cliff's blocks and moss, seen from afar
uniform float macro_islands = 0.5;       // how much of it the islands' rock shows (the cliff all of it)
uniform float lichen_scale = 0.38;       // mossy_rock, 3 m (a little larger crusts)
uniform float soil_scale = 0.32;         // forest_ground_04, 3.15 m
uniform float litter_scale = 0.62;       // forest_leaves_04, 1.5 m
uniform float floor_scale = 1.6;         // Moss001, 0.45 m (its cushions a little larger than life)
uniform float gravel_scale = 0.8;        // Gravel040
uniform float grit_scale = 0.6;          // Gravel040 (about 1.7 m here): the grit and fines between the scree's stones
uniform float stone_scale = 22.0;        // the grit's pieces (cells a metre), 2 to 8 cm across
// How sharply the layers meet by their heights (smaller is crisper).
uniform float blend_sharpness = 0.07;
// Linear albedos (no colour hint: these are the values used). The skerries' granite, dry: a pale pink-grey (about 0.2
// linear, research section 4.2), warmer in big patches; the fjord's wall a darker, cooler gneiss, wet more often.
uniform vec3 granite = vec3(0.2, 0.19, 0.184);
uniform vec3 granite_warm = vec3(0.218, 0.196, 0.182);
uniform vec3 gneiss = vec3(0.068, 0.076, 0.09);
// How much of the crystals' own colour (pink feldspar, dark mica) the granite keeps, and how much of their light and
// shade: weathered granite is muted, its crystals a fine grain over the rock's tone, not a terrazzo.
uniform float feldspar = 0.12;
uniform float crystal_contrast = 0.85;
// The joints (joints()): how dark a crack is drawn, and how much the blocks between them differ in tone.
uniform float joint_strength = 1.0;
uniform float block_tone = 0.16;
// The lichens on the dry rock (research 4.2): grey crusts, yellow-green map lichen on its black line, and the dark
// crusts; orange Xanthoria near the shore (orange_lichen).
uniform vec3 crust_lichen = vec3(0.38, 0.4, 0.34);
uniform vec3 map_lichen = vec3(0.2, 0.23, 0.085);
uniform vec3 moss_dark = vec3(0.016, 0.032, 0.007);
// What turns the moss photograph (a bright spring green) into the Nordic moss: darker, an olive green.
uniform vec3 moss_tint = vec3(0.26, 0.33, 0.2);
uniform vec3 lichen_tint = vec3(0.86, 0.92, 0.8);
// The scree's fines: the wall's gneiss broken down (the scree's stones' own grey, scripts/nordic/clutter.gd), its grit
// a little paler or darker from grain to grain, darker in its hollows and most in the gaps at the stones' feet.
uniform vec3 scree_fines = vec3(0.086, 0.088, 0.094);
uniform float scree_gap = 0.55;
// Under the plants (the cover map): how much darker and greyer the ground is at their roots, and how little of the sky
// it sees there.
uniform float contact_dark = 0.4;
uniform float contact_grey = 0.2;
uniform float contact_occlusion = 0.6;
// The heath's carpet (the cover map's g): the ground under heather and crowberry takes their colour, their dead shoots
// and fallen leaves over a dark peaty duff, so a cushion and the ground in it read as one carpet from ten metres.
uniform vec3 heath_heather = vec3(0.074, 0.054, 0.032);
uniform vec3 heath_crowberry = vec3(0.042, 0.044, 0.018);
uniform float heath_scale = 1.4;        // Moss001 (0.45 m) a little larger than life: leafy shoots from above
uniform float heath_amount = 1.0;
// Below the waterline the rock keeps its own light and shade under a film of olive weed, so the shallows show it.
uniform vec3 weed = vec3(0.7, 0.78, 0.5);
// The shore's zones (research 4.2): black tar lichen (Verrucaria maura), matte even wet, from the water to a ragged
// line tar_height up (higher where the shore is exposed); orange lichen (Caloplaca, Xanthoria) in patches above it.
uniform vec3 tar = vec3(0.021, 0.021, 0.023);
uniform float tar_height = 0.42;
uniform vec3 orange_lichen = vec3(0.4, 0.15, 0.03);
uniform float orange_amount = 0.3;
// The photographs' own means (linear luminance), so their light and shade sit round 1.
uniform float rock_mean = 0.036;
uniform float macro_mean = 0.131;
uniform float lichen_mean = 0.152;
uniform float soil_mean = 0.114;
uniform float gravel_mean = 0.127;
uniform float litter_mean = 0.147;
uniform float floor_mean = 0.229;
// The forest floor's soil (forest_ground_04's grey-brown earth, cones and needles), a little darker.
uniform vec3 soil_tint = vec3(0.6, 0.58, 0.56);
// Fallen pine needles under the crowns: the photograph's rust drawn toward a duller brown.
uniform vec3 litter_tint = vec3(0.5, 0.56, 0.66);
// Dry grass in the clearings: straw, greener in patches.
uniform vec3 straw = vec3(0.1, 0.09, 0.045);
uniform vec3 green_grass = vec3(0.055, 0.075, 0.028);
// The footpaths' gravel: grey granite grit, trodden darker in the middle.
uniform vec3 gravel_tint = vec3(0.72, 0.7, 0.72);
uniform float lichen_amount = 0.75;
uniform float moss_amount = 0.85;
uniform float normal_strength = 1.0;
// How wet everything is (scripts/nordic/light.gd sets it for each light): darker, glossier rock.
uniform float wetness : hint_range(0.0, 1.0) = 0.55;
uniform float sea_level = 0.0;
// Above the sea, the splash band stays wet and glossy (a hand's width over the tar).
uniform float splash_height = 0.5;
// The way the ice moved (Layout.ICE, x and z): faces toward where it came from (stoss) are polished smooth and scored
// with striations along it; the lee faces were plucked and stay rough.
uniform vec2 ice = vec2(0.7071, 0.7071);
uniform float polish = 0.7;
// The loose rocks' material (Materials.loose_rock()): UV is their atlas cell, COLOR a their spray.
uniform bool loose_rock = false;
// How dark the deepest crack is (albedo, and the ambient light it gets); how much paler a worn arris is.
uniform float cavity_albedo = 0.3;
uniform float cavity_occlusion = 0.2;
uniform float edge_wear = 0.22;
// The grain finer near the eye (the loose rocks and the ground's bare rock), to the given distance.
uniform float grain_scale_fine = 1.3;
uniform float fine_distance = 14.0;
// What is built up of the cliff's granite under the stair and the landings (Materials.bedding_rock()): its faces drawn
// in courses along the sheeting joints, broken into blocks (bedding_block: course height, block length, m), each block
// turned a little and lighter or darker, with dark joints between, so it reads as the jointed face beside it.
uniform bool bedding = false;
uniform vec2 bedding_block = vec2(1.1, 1.8);

// The Mason's map table (scripts/nordic/world_map.gd): the world's own ground meshes drawn again in miniature, each
// scaled down by its instance, so the vertex is still the world point it was and every layer is projected at its real
// size (the map is the world seen from above, not a model's colours). Only what lies within map_area (world x0, z0,
// x1, z1) and between map_heights (the model's base, its section cut) is drawn: the table's clean edge. The fine
// detail fades as it would at the distance the miniature stands for (eye distance over map_scale).
uniform bool on_map = false;
uniform vec4 map_area = vec4(0.0);
uniform vec2 map_heights = vec2(-8.0, 1000.0);
uniform float map_scale = 1.0;

float cell_hash(vec2 c) {
	return fract(sin(dot(c, vec2(12.9898, 78.233))) * 43758.5453);
}

vec2 cell_hash2(vec2 c) {
	return fract(sin(vec2(dot(c, vec2(127.1, 311.7)), dot(c, vec2(269.5, 183.3)))) * 43758.5453);
}

// Cells (Voronoi) on a plane: x the distance to the nearest cell's point (in cells), y a value for that cell (0..1),
// z the distance to the second nearest (so z - x is 0 on a border between two cells).
vec3 voronoi(vec2 x) {
	vec2 n = floor(x);
	vec2 f = x - n;
	float best = 8.0;
	float second = 8.0;
	vec2 id = n;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + 0.15 + 0.7 * cell_hash2(n + g) - f;
			float d = dot(r, r);
			if (d < best) {
				second = best;
				best = d;
				id = n + g;
			} else if (d < second) {
				second = d;
			}
		}
	}
	return vec3(sqrt(best), cell_hash(id + 0.71), sqrt(second));
}

// The granite's joints (research 4.1) on the islands, seen from above: one set of near-vertical joints running along
// the way the ice moved (`ice`), a few metres apart and wavering, and a cross set between each pair of them, staggered
// from band to band, so the rock is cut into blocks a few paces across as Bohus granite is. `p` is on the ground (x,
// z), `warp` the large blotches there (-0.5..0.5), `footprint` a pixel's size there (m). Returns x the crack (0..1, its
// width filtered to the pixel), y the damp seam either side of it (0..1), z the block's own value (0..1), w which way the
// surface falls toward the nearest crack (-1..1 across it, in the ground's x, z packed as the sign of the set).
struct Joint {
	float crack;
	float seam;
	float block;
	vec2 toward;
};

Joint rock_joints(vec2 p, vec2 warp, vec2 wiggle, float footprint, float strength) {
	Joint j;
	vec2 along = ice;
	vec2 across = vec2(-ice.y, ice.x);
	float u = dot(p, along);
	float v = dot(p, across);
	// The long set: lines along the ice, about 2.7 m apart, each wavering a metre or so over tens of metres and jagged a little at the hand's scale.
	float long_spacing = 2.7;
	float vs = (v + warp.x * 2.2 + wiggle.x * 0.025) / long_spacing;
	float band = floor(vs);
	float fv = vs - band;
	float d_long = min(fv, 1.0 - fv) * long_spacing;
	// The cross set: shorter, about 2.1 m apart along the ice, each band's set shifted its own way.
	float cross_spacing = 2.1 * mix(0.7, 1.35, cell_hash(vec2(band, 3.1)));
	float us = (u + warp.y * 1.5 + wiggle.y * 0.02) / cross_spacing + cell_hash(vec2(band, 7.7)) * 5.0;
	float column = floor(us);
	float fu = us - column;
	float d_cross = min(fu, 1.0 - fu) * cross_spacing;
	// Some joints die out (a long one less often than a cross one).
	float keep_long = smoothstep(0.25, 0.4, cell_hash(vec2(band, floor(u / 7.0))) * 0.6 + warp.y + 0.5);
	float keep_cross = step(0.28, cell_hash(vec2(band, column) + 0.37));
	float width = 0.007 + 0.006 * (wiggle.y + 0.5);
	float f = max(footprint, 0.0005);
	float energy = min(1.0, (2.0 * width + 0.003) / f);
	float line_long = smoothstep(width + f, max(width - f, 0.0), d_long) * energy * keep_long;
	float line_cross = smoothstep(width * 0.8 + f, max(width * 0.8 - f, 0.0), d_cross) * energy * keep_cross * 0.85;
	j.crack = max(line_long, line_cross) * strength;
	j.seam = max(smoothstep(0.32, 0.0, d_long) * keep_long, smoothstep(0.22, 0.0, d_cross) * keep_cross * 0.7) * strength;
	j.block = cell_hash(vec2(band, column) + 0.13);
	// The arris either side of a crack rounded down into it (within 7 cm).
	float lip_long = (1.0 - smoothstep(0.0, 0.07, d_long)) * keep_long * (fv < 0.5 ? -1.0 : 1.0);
	float lip_cross = (1.0 - smoothstep(0.0, 0.06, d_cross)) * keep_cross * (fu < 0.5 ? -1.0 : 1.0);
	j.toward = (across * lip_long + along * lip_cross) * strength * min(1.0, 0.03 / f);
	return j;
}

varying vec3 world_position;
varying vec3 world_normal;
varying vec3 world_tangent;
varying vec3 world_binormal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	if (on_map) {
		world_position = VERTEX;
		world_normal = normalize(NORMAL);
	}
	if (loose_rock && on_map) {
		world_tangent = normalize(TANGENT);
		world_binormal = normalize(BINORMAL);
	} else if (loose_rock) {
		world_tangent = normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz);
		world_binormal = normalize((MODEL_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	} else {
		world_tangent = vec3(1.0, 0.0, 0.0);
		world_binormal = vec3(0.0, 0.0, 1.0);
	}
}

// The two projections a surface faces most (0: along x, the yz plane; 1: along y, from above; 2: along z) and their
// weights, as Quilez's biplanar mapping.
struct Planes {
	int a;
	int b;
	float wa;
	float wb;
};

Planes planes(vec3 n) {
	vec3 m = abs(n);
	Planes q;
	if (m.x >= m.y && m.x >= m.z) {
		q.a = 0;
		q.b = m.y >= m.z ? 1 : 2;
	} else if (m.y >= m.z) {
		q.a = 1;
		q.b = m.x >= m.z ? 0 : 2;
	} else {
		q.a = 2;
		q.b = m.x >= m.y ? 0 : 1;
	}
	float wa = q.a == 0 ? m.x : (q.a == 1 ? m.y : m.z);
	float wb = q.b == 0 ? m.x : (q.b == 1 ? m.y : m.z);
	vec2 w = clamp((vec2(wa, wb) - 0.5773) / (1.0 - 0.5773), 0.0, 1.0);
	w = pow(w, vec2(1.5));
	float total = max(w.x + w.y, 0.0001);
	q.wa = w.x / total;
	q.wb = w.y / total;
	return q;
}

vec2 project(vec3 p, int axis) {
	return axis == 0 ? p.zy : (axis == 1 ? p.xz : p.xy);
}

vec4 biplanar(sampler2D tex, vec3 p, vec3 dx, vec3 dy, Planes q, float scale, vec2 shift) {
	vec4 a = textureGrad(tex, project(p, q.a) * scale + shift, project(dx, q.a) * scale, project(dy, q.a) * scale);
	vec4 b = textureGrad(tex, project(p, q.b) * scale + shift, project(dx, q.b) * scale, project(dy, q.b) * scale);
	return a * q.wa + b * q.wb;
}

// One projection's sample (the one the surface faces most): enough for what is seen at a size.
vec4 planar(sampler2D tex, vec3 p, vec3 dx, vec3 dy, int axis, float scale, vec2 shift) {
	return textureGrad(tex, project(p, axis) * scale + shift, project(dx, axis) * scale, project(dy, axis) * scale);
}

// A tangent-space (OpenGL) normal map sample on one projection, as a world-space normal (the whiteout blend).
vec3 to_world(vec3 t, vec3 n, int axis, float strength) {
	t = t * 2.0 - 1.0;
	t.xy *= strength;
	if (axis == 0) {
		t = vec3(t.xy + n.zy, abs(t.z) * n.x);
		return t.zyx;
	} else if (axis == 1) {
		t = vec3(t.xy + n.xz, abs(t.z) * n.y);
		return t.xzy;
	}
	t = vec3(t.xy + n.xy, abs(t.z) * n.z);
	return t;
}

vec3 biplanar_normal(sampler2D tex, vec3 p, vec3 dx, vec3 dy, vec3 n, Planes q, float scale, vec2 shift, float strength) {
	vec3 a = textureGrad(tex, project(p, q.a) * scale + shift, project(dx, q.a) * scale, project(dy, q.a) * scale).xyz;
	vec3 b = textureGrad(tex, project(p, q.b) * scale + shift, project(dx, q.b) * scale, project(dy, q.b) * scale).xyz;
	return normalize(to_world(a, n, q.a, strength) * q.wa + to_world(b, n, q.b, strength) * q.wb);
}

// A ground layer seen from above: its normal map (whiteout) about the surface's normal.
vec3 ground_normal(vec3 t, vec3 n, float strength) {
	t = t * 2.0 - 1.0;
	return normalize(vec3(t.x * strength + n.x, abs(t.z) * n.y, t.y * strength + n.z));
}

float luminance(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

// ---- hex tiling (Mikkelsen 2022, "Practical Real-Time Hex-Tiling", JCGT 11(2); MIT code mmikk/hextile-demo) ----------
// A plane's UV on a hexagonal lattice: the three hexes a point lies between, each sampled at a random shift and turn
// of its own, and blended by how near their centres the point lies, sharpened by what each sample shows.
struct Hex {
	vec2 uv0;
	vec2 uv1;
	vec2 uv2;
	mat2 r0;
	mat2 r1;
	mat2 r2;
	vec2 dx;
	vec2 dy;
	vec3 w;
};

vec2 hex_hash(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

mat2 hex_turn(vec2 vertex, float amount) {
	float angle = (hex_hash(vertex + 0.37).x - 0.5) * 6.2831853 * amount;
	float c = cos(angle);
	float s = sin(angle);
	return mat2(vec2(c, s), vec2(-s, c));
}

Hex hex_grid(vec2 uv, vec2 dx, vec2 dy, float turn) {
	Hex h;
	const float SCALE = 3.4641016; // 2 sqrt(3): about three hexes across a tile
	vec2 st = uv * SCALE;
	vec2 skew = vec2(st.x - 0.57735027 * st.y, 1.15470054 * st.y);
	vec2 base = floor(skew);
	vec3 t = vec3(fract(skew), 0.0);
	t.z = 1.0 - t.x - t.y;
	float s = step(0.0, -t.z);
	float s2 = 2.0 * s - 1.0;
	h.w = vec3(-t.z * s2, s - t.y * s2, s - t.x * s2);
	vec2 v0 = base + vec2(s, s);
	vec2 v1 = base + vec2(s, 1.0 - s);
	vec2 v2 = base + vec2(1.0 - s, s);
	vec2 c0 = vec2(v0.x + 0.5 * v0.y, 0.8660254 * v0.y) / SCALE;
	vec2 c1 = vec2(v1.x + 0.5 * v1.y, 0.8660254 * v1.y) / SCALE;
	vec2 c2 = vec2(v2.x + 0.5 * v2.y, 0.8660254 * v2.y) / SCALE;
	h.r0 = hex_turn(v0, turn);
	h.r1 = hex_turn(v1, turn);
	h.r2 = hex_turn(v2, turn);
	h.uv0 = h.r0 * (uv - c0) + c0 + hex_hash(v0);
	h.uv1 = h.r1 * (uv - c1) + c1 + hex_hash(v1);
	h.uv2 = h.r2 * (uv - c2) + c2 + hex_hash(v2);
	h.dx = dx;
	h.dy = dy;
	return h;
}

// Sharpens the lattice's weights by a metric per sample (its brightness or its height): the brighter or higher of
// two hexes wins their seam, as a height blend, so the seams follow what the photograph shows.
void hex_weigh(inout Hex h, vec3 metric) {
	vec3 w = h.w * pow(vec3(1.0) + metric * 2.0, vec3(3.0));
	w = pow(w, vec3(5.0));
	h.w = w / max(w.x + w.y + w.z, 1e-6);
}

vec4 hex_sample(sampler2D tex, Hex h, int k) {
	if (k == 0) {
		return textureGrad(tex, h.uv0, h.r0 * h.dx, h.r0 * h.dy);
	} else if (k == 1) {
		return textureGrad(tex, h.uv1, h.r1 * h.dx, h.r1 * h.dy);
	}
	return textureGrad(tex, h.uv2, h.r2 * h.dx, h.r2 * h.dy);
}

vec4 hex_blend(sampler2D tex, Hex h) {
	return hex_sample(tex, h, 0) * h.w.x + hex_sample(tex, h, 1) * h.w.y + hex_sample(tex, h, 2) * h.w.z;
}

// A normal map hex tiled: each sample's slope turned back by its hex's turn (packed again, 0..1).
vec3 hex_normal(sampler2D tex, Hex h) {
	vec2 a = transpose(h.r0) * (hex_sample(tex, h, 0).xy * 2.0 - 1.0);
	vec2 b = transpose(h.r1) * (hex_sample(tex, h, 1).xy * 2.0 - 1.0);
	vec2 c = transpose(h.r2) * (hex_sample(tex, h, 2).xy * 2.0 - 1.0);
	vec2 xy = a * h.w.x + b * h.w.y + c * h.w.z;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy)))) * 0.5 + 0.5;
}

// Albedo hex tiled, its weights sharpened by the samples' brightness (and returned in `h`, for the layer's other maps).
vec3 hex_albedo(sampler2D tex, inout Hex h) {
	vec3 a = hex_sample(tex, h, 0).rgb;
	vec3 b = hex_sample(tex, h, 1).rgb;
	vec3 c = hex_sample(tex, h, 2).rgb;
	hex_weigh(h, vec3(luminance(a), luminance(b), luminance(c)));
	return a * h.w.x + b * h.w.y + c * h.w.z;
}

// How much of a layer lies over what is under it, by height: `amount` its mask (0..1), `over` and `under` the two
// layers' heights (0..1, from their textures). The mask decides where it can be, the heights decide the edge's shape,
// and `blend_sharpness` how crisp that edge is: moss fills a crack before it covers the boss beside it.
float over(float amount, float over_height, float under_height) {
	if (amount <= 0.0) {
		return 0.0;
	}
	if (amount >= 1.0) {
		return 1.0;
	}
	return smoothstep(-blend_sharpness, blend_sharpness, (amount - 0.5) * 2.4 + (over_height - under_height));
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 p = world_position;
	if (on_map && (p.x < map_area.x || p.z < map_area.y || p.x > map_area.z || p.z > map_area.w || p.y < map_heights.x || p.y > map_heights.y)) {
		discard;
	}
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	float eye_distance = length(VERTEX) / map_scale;
	// The drawn triangle's own normal. Where it turns well away from the smoothed one (a sheer step drawn between
	// gentle samples), the projection follows the triangle: no texture smeared down a riser.
	vec3 face = normalize(cross(dy, dx));
	face *= sign(dot(face, n) + 0.0001);
	float facet = loose_rock ? 0.0 : smoothstep(0.08, 0.3, 1.0 - dot(face, n));
	vec3 pn = normalize(mix(n, face, facet));
	// And a sheer step is lit as the faceted block it is, not as a soft lump (a gentler facet keeps the smoothed
	// normal: lit as its triangle it reads as one, a flat wedge of light or shade on the rock).
	n = normalize(mix(n, face, smoothstep(0.2, 0.45, 1.0 - dot(face, n)) * 0.6));
	float crevice = COLOR.r;
	float soil = COLOR.g;
	float clearing = COLOR.b;
	float cliff = loose_rock ? 0.25 : COLOR.a;
	float scree = loose_rock ? 0.0 : UV.x;
	float spray = loose_rock ? COLOR.a : max(UV.y, 0.0);
	float shelter = loose_rock ? 0.0 : max(-UV.y, 0.0);
	float litter = UV2.x;
	float path = UV2.y;
	// The loose rocks' own baked maps: the weathered rock's relief as their normal, its occlusion, curvature, cavity.
	float cavity = 0.0;
	float curvature = 0.5;
	float baked_occlusion = 1.0;
	if (loose_rock) {
		vec3 atlas = texture(atlas_ao, UV).rgb;
		baked_occlusion = atlas.r;
		curvature = atlas.g;
		cavity = atlas.b;
		vec2 slope = (texture(atlas_normal, UV).xy * 2.0 - 1.0) * vec2(1.0, atlas_green) * atlas_strength;
		vec3 t = normalize(world_tangent - n * dot(n, world_tangent));
		vec3 b = normalize(world_binormal - n * dot(n, world_binormal));
		n = normalize(t * slope.x + b * slope.y + n * sqrt(max(0.0, 1.0 - dot(slope, slope))));
	}
	float up = clamp(n.y, 0.0, 1.0);
	float steep = 1.0 - smoothstep(0.5, 0.82, up);
	Planes q = planes(pn);
	// Large and small blotches, laid on the plane the surface faces (so a wall gets its own, not streaks).
	vec2 flat_p = q.a == 1 ? p.xz : (q.a == 0 ? p.zy : p.xy);
	vec2 big = texture(blotches, flat_p * 0.011).rg;
	vec2 small = texture(blotches, flat_p * 0.09 + vec2(0.37, 0.11)).rg;
	// Glacial polish (research 4.1): the faces toward where the ice came from were ground smooth, the islands' tops
	// too; the lee faces were plucked and stay rough. Not the fjord's wall, not under the sea.
	float stoss = clamp(smoothstep(-0.05, 0.35, dot(n.xz, -ice)) + 0.35 * up, 0.0, 1.0) * (1.0 - cliff) * polish;

	// Granite: the crystals of a granite (pink feldspar, grey quartz, dark mica) at their real size, as light and shade
	// with a little of their own colour, over a pink-grey that is warmer or cooler in big patches (the wall's gneiss
	// darker and cooler).
	// Only the crystals' local light and shade is kept (each sample over the same photograph blurred a few mips), so the
	// desert varnish of the scanned boulder never shows as blotches; the brightest crystals take feldspar's pink.
	float grain_strength = normal_strength * mix(1.0, 0.45, stoss);
	float wall = smoothstep(0.35, 0.65, cliff);
	vec3 rock = vec3(0.0);
	vec3 normal = n;
	float shade = 1.0;
	float roughness = 0.8;
	float occlusion = 1.0;
	float rock_height = 0.5;
	// How true the projections are to the drawn triangle: where they meet it at a slant (the field's risers, a smoothed
	// normal over a step) the crystals would be drawn out into streaks, so there they fade to the photograph's blurred
	// tone, and the land's risers take the fractured rock's cracks instead (as the wall does), in the granite's colour.
	float true_a = abs(q.a == 0 ? face.x : (q.a == 1 ? face.y : face.z));
	float true_b = abs(q.b == 0 ? face.x : (q.b == 1 ? face.y : face.z));
	float crisp = smoothstep(0.45, 0.85, true_a * q.wa + true_b * q.wb);
	float riser = loose_rock ? 0.0 : (1.0 - smoothstep(0.35, 0.75, true_a * q.wa + true_b * q.wb)) * (1.0 - wall);
	float cracked = wall + riser;
	if (cracked < 1.0) {
		vec3 crystals = biplanar(grain_albedo, p, dx, dy, q, grain_scale, vec2(0.0)).rgb;
		vec3 blurred = biplanar(grain_albedo, p, dx * 20.0, dy * 20.0, q, grain_scale, vec2(0.0)).rgb;
		// Weathered: the crystals muted to a fine grain over the rock's tone, a little crisper where the ice or the sea
		// scoured the rock fresh (in patches, and on the polished faces), fainter on steep faces.
		float ratio = clamp(luminance(crystals) / max(luminance(blurred), 0.004), 0.25, 2.2);
		float fresh = smoothstep(0.35, 0.8, small.r * 0.7 + stoss * 0.35);
		float contrast = crystal_contrast * mix(0.75, 1.3, fresh) * (1.0 - 0.4 * steep * (1.0 - float(loose_rock) * 0.6));
		float speckle = 1.0 + (ratio - 1.0) * contrast * crisp;
		grain_strength *= mix(0.35, 1.0, crisp);
		float pink = smoothstep(1.02, 1.3, speckle) * feldspar * 2.0;
		// The rock's own tone: warmer or cooler in big patches, lighter or darker from metre to metre.
		vec3 granite_here = mix(granite, granite_warm, smoothstep(0.3, 0.8, big.r));
		float metre = texture(blotches, flat_p * 0.23 + vec2(0.61, 0.07)).r;
		vec3 skerry = granite_here * speckle * mix(vec3(1.0), vec3(1.1, 0.98, 0.94), pink) * (0.88 + 0.24 * small.g) * (0.86 + 0.28 * metre);
		vec3 skerry_normal = biplanar_normal(grain_normal, p, dx, dy, n, q, grain_scale, vec2(0.0), grain_strength);
		vec3 arm = planar(grain_arm, p, dx, dy, q.a, grain_scale, vec2(0.0)).rgb;
		rock = skerry * (1.0 - cracked);
		normal = skerry_normal;
		shade = speckle;
		roughness = mix(0.6, 0.92, arm.g);
		occlusion = mix(1.0, arm.r, 0.7);
		rock_height = planar(grain_height, p, dx, dy, q.a, grain_scale, vec2(0.0)).r;
	}
	if (cracked > 0.0) {
		// The fjord's wall: darker gneiss, broken by the fractured rock's grain and cracks at two sizes (and the land's
		// risers the same, in the granite's colour, a shade darker).
		vec3 cracks = biplanar(rock_albedo, p, dx, dy, q, rock_scale, vec2(0.0)).rgb;
		float wall_shade = luminance(cracks) / rock_mean;
		vec3 base = mix(mix(granite, granite_warm, smoothstep(0.3, 0.8, big.r)) * 0.8, gneiss, wall / max(cracked, 0.001));
		vec3 wall_rock = mix(base, base * vec3(1.12, 1.06, 1.0), smoothstep(0.3, 0.8, big.r)) * clamp(wall_shade, 0.1, 2.5) * (0.85 + 0.3 * small.g);
		vec3 wall_normal = biplanar_normal(rock_normal, p, dx, dy, n, q, rock_scale, vec2(0.0), normal_strength * 1.15);
		vec3 wall_arm = planar(rock_arm, p, dx, dy, q.a, rock_scale, vec2(0.0)).rgb;
		rock += wall_rock * cracked;
		normal = normalize(mix(normal, wall_normal, cracked));
		shade = mix(shade, wall_shade, cracked);
		roughness = mix(roughness, mix(0.55, 0.92, wall_arm.g), cracked);
		occlusion = mix(occlusion, wall_arm.r, cracked);
		rock_height = mix(rock_height, clamp(0.7 * smoothstep(0.6, 0.99, wall_arm.r) + 0.3 * clamp(wall_shade * 0.5, 0.0, 1.0), 0.0, 1.0), cracked);
	}
	vec3 normal_large = biplanar_normal(rock_normal, p, dx, dy, n, q, rock_scale_large, vec2(0.41, 0.73), normal_strength * mix(0.8, 0.4, stoss));
	normal = normalize(normal + normal_large - n);
	// The joints on the islands' rock (not the wall's gneiss, not a loose rock: theirs are baked): dark cracks with a
	// damp seam either side, the arrises rounded down into them, each block between them its own tone.
	float footprint = max(length(dx), length(dy));
	float seam = 0.0;
	float joint_crack = 0.0;
	if (!loose_rock && wall < 1.0) {
		vec2 warp = texture(blotches, p.xz * 0.021 + vec2(0.3, 0.9)).rg - 0.5;
		vec2 wiggle = texture(blotches, p.xz * 1.6 + vec2(0.5, 0.2)).rg - 0.5;
		float jointed = joint_strength * (1.0 - wall) * smoothstep(0.3, 0.65, up) * smoothstep(-0.6, -0.1, p.y - sea_level);
		Joint j = rock_joints(p.xz, warp, wiggle * 2.0, footprint, jointed);
		joint_crack = j.crack;
		seam = j.seam;
		rock *= mix(vec3(1.0), (1.0 - block_tone + 2.0 * block_tone * j.block) * mix(vec3(0.97, 0.99, 1.02), vec3(1.04, 0.99, 0.95), j.block), jointed);
		rock *= 1.0 - 0.82 * j.crack;
		normal = normalize(normal + vec3(j.toward.x, 0.0, j.toward.y) * 0.3);
		rock_height = clamp(rock_height - j.crack * 0.5 - j.seam * 0.12, 0.0, 1.0);
		occlusion *= 1.0 - 0.6 * j.crack;
	}
	// Bedding: which block of its face this is (courses stepping between blocks), and that block's turn and shade.
	float block_shade = 1.0;
	if (bedding && abs(face.y) < 0.6) {
		float s = abs(face.x) > abs(face.z) ? p.z : p.x;
		float shift = cell_hash(vec2(floor(s / 2.3), 3.0)) * 0.3;
		float course = floor((p.y + shift) / bedding_block.x);
		float stagger = cell_hash(vec2(course, 5.0)) * bedding_block.y;
		float block = floor((s + stagger) / bedding_block.y);
		vec2 c = vec2(course, block);
		float h = cell_hash(c);
		vec3 across = normalize(cross(vec3(0.0, 1.0, 0.0), face));
		vec3 tilt = across * (cell_hash(c + 17.0) - 0.5) * 0.7 + vec3(0.0, 1.0, 0.0) * (cell_hash(c + 31.0) - 0.45) * 0.8;
		normal = normalize(normal + tilt);
		block_shade = 0.8 + 0.36 * h;
	}
	// Up close the grain again at a finer size, so rock at arm's length is never soft (the loose rocks and the bare rock
	// of the islands; the wall is seen from further off).
	float near_eye = (1.0 - smoothstep(fine_distance * 0.5, fine_distance, eye_distance)) * (1.0 - cliff * 0.8);
	if (near_eye > 0.0) {
		vec3 normal_fine = biplanar_normal(grain_normal, p, dx, dy, n, q, grain_scale_fine, vec2(0.67, 0.29), grain_strength * 0.6);
		normal = normalize(normal + (normal_fine - n) * near_eye);
	}
	// Striations on the polished faces: fine scratches drawn out along the ice's way, near the eye.
	if (stoss > 0.05 && eye_distance < 25.0) {
		vec2 across_ice = vec2(-ice.y, ice.x);
		vec2 at = vec2(dot(p.xz, across_ice) * 2.3, dot(p.xz, ice) * 0.045);
		float e = 0.006;
		float s0 = texture(blotches, at).g;
		float s1 = texture(blotches, at + vec2(e * 2.3, 0.0)).g;
		float scratch = (s1 - s0) / e * 0.004 * stoss * (1.0 - smoothstep(12.0, 25.0, eye_distance));
		normal = normalize(normal + vec3(across_ice.x, 0.0, across_ice.y) * scratch);
	}
	// The larger cracks' occlusion; the polished faces smoother.
	float large_ao = planar(rock_arm, p, dx, dy, q.a, rock_scale_large, vec2(0.41, 0.73)).r;
	roughness = mix(roughness, 0.5, stoss * 0.8);
	occlusion *= mix(1.0, large_ao, 0.5) * baked_occlusion;
	rock_height = clamp(rock_height * 0.8 + (large_ao - 0.7) * 0.5, 0.0, 1.0);
	rock *= mix(1.0, smoothstep(0.2, 0.9, large_ao), 0.25);

	// From afar: an aerial scan of a mossy granite wall gives the cliff's big blocks their light and shade and its
	// moss where the scan has it, and the islands' rock the same more faintly, so no slope repeats one tile.
	float moss_macro = 0.0;
	float macro_weight = mix(macro_islands, 1.0, cliff);
	{
		vec3 macro = planar(macro_albedo, p, dx, dy, q.a, macro_scale, vec2(0.17, 0.53)).rgb;
		float green = clamp((macro.g - max(macro.r, macro.b)) * 9.0, 0.0, 1.0);
		moss_macro = green * macro_weight;
		rock *= mix(1.0, clamp(luminance(macro) / macro_mean, 0.45, 1.6), macro_weight * (1.0 - green * 0.7));
	}
	// The wall in broad bands of lighter and darker rock, drawn out down the face (as weathering and the rock's own
	// layers draw them), so its height never reads as one repeated texture (LOOK_PLAYBOOK action 19).
	float along_face = q.a == 0 ? p.z : p.x;
	if (cliff > 0.5) {
		float band = texture(blotches, vec2(along_face * 0.0045, p.y * 0.0021) + vec2(0.71, 0.23)).g;
		float band_fine = texture(blotches, vec2(along_face * 0.016, p.y * 0.0055) + vec2(0.13, 0.57)).r;
		rock *= mix(1.0, mix(0.66, 1.55, smoothstep(0.25, 0.8, band * 0.75 + band_fine * 0.35)), cliff * steep);
	}
	// The loose rocks' arrises a little paler (fresh rock where they were knocked and worn), their hollows darker.
	if (loose_rock) {
		float edge = smoothstep(0.56, 0.85, curvature);
		float hollow = smoothstep(0.46, 0.2, curvature);
		rock *= (1.0 + edge_wear * edge) * (1.0 - 0.3 * hollow);
		roughness = mix(roughness, 0.7, edge * 0.5);
	}

	// Lichen on rock that faces the sky or stands proud and dry: pale grey-green crusts in their own speckled shapes
	// (the lichened rock scan's crusts are its yellow-green and pale parts), more in some patches than others; less on
	// a worn arris. The cliff's face keeps its dark wet gneiss: far less lichen there than on the islands' dry tops.
	float exposed = (1.0 - crevice) * smoothstep(0.1, 0.6, up + 0.35 * cliff + 0.2 * (1.0 - steep)) * (1.0 - 0.6 * cliff) * smoothstep(-0.3, 0.15, n.y);
	exposed *= 1.0 - smoothstep(0.6, 0.9, curvature) * 0.7;
	exposed *= 1.0 - joint_crack;
	vec3 lichen_color = planar(lichen_albedo, p, dx, dy, q.a, lichen_scale, vec2(0.29, 0.61)).rgb;
	float crust = clamp(((lichen_color.r + lichen_color.g) * 0.5 - lichen_color.b) * 6.0 + (luminance(lichen_color) / lichen_mean - 1.0) * 0.6, 0.0, 1.0);
	// Where the lichens grow thick: colonies in patches a metre or a few across, none on the wall's wet face.
	float colonies = clamp(small.r * 0.8 + big.g * 0.5 + texture(blotches, flat_p * 0.17 + vec2(0.2, 0.8)).g * 0.7 - 0.62, 0.0, 1.0);
	colonies = clamp(colonies * 2.2, 0.0, 1.0) * exposed * lichen_amount * (1.0 - wall);
	vec3 albedo = rock;
	float lichen = 0.0;
	if (colonies > 0.003) {
		// Each lichen a rosette of its own size and kind (research 4.2), its edge lobed: grey crusts to about 25 cm,
		// some of them the dark crusts; map lichen's yellow-green areoles on their black line, smaller; drawn as their
		// share of a pixel where they are too small to see.
		vec2 lobes = (texture(blotches, flat_p * 1.3 + vec2(0.11, 0.57)).rg - 0.5) * 0.9;
		float grey = 0.3;
		float dark = 0.08;
		float tone = 0.5;
		float map_spot = 0.05;
		float map_rim = 0.03;
		if (footprint < 0.06) {
			vec3 vc = voronoi(flat_p * 4.0 + lobes);
			float r = mix(0.2, 0.48, fract(vc.y * 7.3));
			float spot = 1.0 - smoothstep(r * 0.78, r, vc.x);
			float near = smoothstep(0.06, 0.025, footprint);
			grey = mix(grey, spot * step(0.3, vc.y), near);
			dark = mix(dark, spot * step(0.18, vc.y) * (1.0 - step(0.3, vc.y)), near);
			tone = mix(tone, vc.y, near);
			if (footprint < 0.025) {
				vec3 vm = voronoi(flat_p * 9.0 + lobes * 1.3 + 3.7);
				float rm = mix(0.18, 0.42, fract(vm.y * 5.1));
				float near_m = smoothstep(0.025, 0.01, footprint);
				float m = (1.0 - smoothstep(rm * 0.85, rm, vm.x)) * step(0.82, vm.y);
				map_spot = mix(map_spot, m, near_m);
				map_rim = mix(map_rim, m * smoothstep(rm * 0.62, rm * 0.8, vm.x), near_m);
			}
		}
		float grey_l = clamp(grey * colonies * 1.4, 0.0, 1.0) * (0.7 + 0.3 * crust);
		float dark_l = clamp(dark * colonies * 1.4, 0.0, 1.0);
		float map_l = clamp(map_spot * colonies * 1.6, 0.0, 1.0) * (1.0 - 0.5 * steep);
		albedo = mix(albedo, crust_lichen * (0.78 + 0.44 * crust) * (0.88 + 0.24 * tone), grey_l);
		albedo = mix(albedo, vec3(0.04, 0.042, 0.036) * (0.8 + 0.6 * crust), dark_l * 0.85);
		albedo = mix(albedo, map_lichen * (0.85 + 0.3 * crust), map_l * (1.0 - map_rim));
		albedo = mix(albedo, vec3(0.026, 0.026, 0.024), map_l * map_rim);
		lichen = max(max(grey_l, dark_l), map_l);
	}
	roughness = mix(roughness, 0.85, lichen);

	// Moss: in the crevices and hollows (and where a rock or a wall meets the ground), on ledges and benches (where
	// the face turns up), in the cliff's own moss, in a loose rock's cracks and partings, and in patches on the islands;
	// it fills the low parts of the rock first (its height), soft and springy, so the rock's relief fades under it. Not
	// in the splash zone.
	float ledge = smoothstep(0.45, 0.85, up) * cliff;
	// On the wall, moss also fills the grain's own cracks and joints (09: moss between the wet blocks).
	float joints = (1.0 - smoothstep(0.35, 0.8, shade)) * cliff * smoothstep(0.35, 0.6, small.r + big.g * 0.3);
	float moss_cover = crevice * 1.1 + ledge * 1.0 + moss_macro * 1.1 + joints * 0.9 + (small.g - 0.6) * 0.9 + (big.r - 0.62) * 0.6 * (1.0 - cliff);
	// Moss in the islands' joints, here and there.
	moss_cover += (joint_crack * 0.9 + seam * 0.12) * smoothstep(0.45, 0.7, small.g + big.r * 0.3);
	moss_cover += cavity * 0.6 * smoothstep(-0.2, 0.5, n.y);
	moss_cover = clamp(moss_cover, 0.0, 1.0) * smoothstep(0.8, 2.2, p.y - sea_level) * moss_amount * (1.0 - spray * 0.4) * (1.0 - shelter);
	// The moss's own cushions (its displacement map), on the projection the surface faces.
	float clump_height = planar(floor_height, p, dx, dy, q.a, floor_scale, vec2(0.53, 0.19)).r;
	float moss = over(moss_cover, clump_height * 0.55, rock_height * 0.45);
	if (moss > 0.003) {
		// The moss photograph drawn toward an olive green: every cushion its own light and shade, never one flat
		// green; browner in patches.
		vec3 moss_tex = planar(floor_albedo, p, dx, dy, q.a, floor_scale, vec2(0.53, 0.19)).rgb;
		vec3 moss_color = moss_tex * mix(moss_tint, moss_tint * vec3(1.3, 0.95, 0.75), smoothstep(0.55, 0.8, big.g) * 0.6);
		moss_color *= 0.8 + 0.4 * clump_height + up * 0.15;
		// Between the cushions, where it lies on the ground, fallen needles (never one even carpet).
		if (up > 0.6) {
			vec3 needles = planar(litter_albedo, p, dx, dy, q.a, litter_scale, vec2(0.13, 0.41)).rgb;
			needles = mix(vec3(luminance(needles)), needles, 0.7) * litter_tint;
			float between = (1.0 - smoothstep(0.25, 0.6, clump_height)) * smoothstep(0.35, 0.7, small.g + big.r * 0.4) * smoothstep(0.6, 0.85, up);
			moss_color = mix(moss_color, needles, between * 0.85);
		}
		albedo = mix(albedo, moss_color, moss);
	}
	roughness = mix(roughness, 0.88, moss);
	normal = normalize(mix(normal, n, moss * 0.65));
	occlusion = mix(occlusion, 0.7 + 0.3 * clump_height, moss);

	// Forest floor where soil gathers, clearings and paths: the pine forest's soil and duff, the moss in patches,
	// fallen needles under the crowns, dry grass in the clearings and gravel on the paths, each hex tiled and each by its
	// own height where they meet (09: "forest floor"). The rock's bosses come through the thin soil in outcrops.
	float outcrop = smoothstep(0.6, 0.76, small.r * 0.55 + big.r * 0.5);
	float soil_mask = smoothstep(0.45, 0.8, soil + (big.g - 0.5) * 0.6 + litter * 0.4) * (1.0 - moss * 0.6);
	soil_mask *= 1.0 - outcrop * 0.9;
	soil_mask = max(soil_mask, max(clearing, path) * (1.0 - outcrop * 0.7));
	soil_mask = max(soil_mask, shelter * (1.0 - outcrop * 0.5));
	if (soil_mask > 0.003) {
		// Patches a few metres across (moss or grass), a finer mottle within them, and a finer one still, so the floor
		// is never one even colour from any distance.
		float patches = texture(blotches, p.xz * 0.06 + vec2(0.13, 0.71)).r;
		float mottle = texture(blotches, p.xz * 0.08 + vec2(0.57, 0.29)).g;
		float fine = texture(blotches, p.xz * 0.33 + vec2(0.21, 0.67)).g;
		// The soil: grey-brown earth with cones, twigs and needles.
		Hex hs = hex_grid(p.xz * soil_scale, dx.xz * soil_scale, dy.xz * soil_scale, 1.0);
		vec3 duff_tex = hex_albedo(soil_albedo, hs);
		float duff_height = hex_blend(soil_height, hs).r;
		vec3 duff = mix(vec3(luminance(duff_tex)), duff_tex, 0.75) * soil_tint * (0.85 + 0.3 * fine);
		vec3 soil_n = hex_normal(soil_normal, hs);
		vec3 soil_color = mix(duff, moss_dark * 1.4 * clamp(duff_height * 2.0, 0.4, 1.5), 0.15 * (1.0 - clearing));
		float soil_height_now = duff_height;
		float soil_ao = 0.75 + 0.25 * duff_height;
		// Dry grass in the clearings: the soil's photograph turned and at another size, straw-coloured, greener in
		// patches (the flora's grass stands in it).
		float w_grass = clamp(smoothstep(0.4, 0.7, (1.0 - patches) * 0.6 + mottle * 0.3 + fine * 0.3) * (0.3 + 0.7 * clearing) + clearing * 0.35, 0.0, 1.0) * (1.0 - litter * 0.8) * (1.0 - shelter);
		if (w_grass > 0.01) {
			Hex hg = hex_grid(p.xz * soil_scale * 0.71 + vec2(0.31, 0.47), dx.xz * soil_scale * 0.71, dy.xz * soil_scale * 0.71, 1.0);
			vec3 grass_tex = hex_albedo(soil_albedo, hg);
			float grass_height = clamp(luminance(grass_tex) / soil_mean * 0.5, 0.0, 1.0);
			vec3 grass = luminance(grass_tex) / soil_mean * mix(straw, green_grass, smoothstep(0.35, 0.75, fine * 0.6 + mottle * 0.5)) * (0.8 + 0.4 * mottle);
			float g = over(w_grass, grass_height, soil_height_now);
			soil_color = mix(soil_color, grass, g);
			soil_height_now = mix(soil_height_now, grass_height, g);
		}
		// Fallen pine needles, thickest under the crowns and drifted in patches elsewhere.
		float w_litter = clamp(litter * 1.2 + 0.2 + (mottle - 0.5) * 0.9, 0.0, 1.0) * (1.0 - clearing * 0.6 * (1.0 - shelter));
		if (w_litter > 0.01) {
			Hex hl = hex_grid(p.xz * litter_scale + vec2(0.31, 0.47), dx.xz * litter_scale, dy.xz * litter_scale, 1.0);
			vec3 needles = hex_albedo(litter_albedo, hl);
			float needle_height = hex_blend(litter_height, hl).r;
			float l = over(w_litter, needle_height, soil_height_now);
			// (Out of the rain under a floor the needles are dry: paler and greyer.)
			vec3 needle_color = mix(vec3(luminance(needles)), needles, 0.7 - 0.25 * shelter) * litter_tint * (0.85 + 0.3 * fine) * (1.0 + 0.35 * shelter);
			soil_color = mix(soil_color, needle_color, l);
			soil_n = mix(soil_n, hex_normal(litter_normal, hl), l);
			soil_height_now = mix(soil_height_now, needle_height, l);
			soil_ao = mix(soil_ao, 0.7 + 0.3 * needle_height, l);
		}
		// Moss cushions over it all where the floor is damp and shaded (less in the clearings and under thick needles).
		float w_moss = clamp(smoothstep(0.5, 0.8, patches * 0.6 + small.r * 0.25 + fine * 0.3) * (1.0 - clearing * 0.35) * (1.0 - litter * 0.5), 0.0, 1.0) * (1.0 - shelter);
		if (w_moss > 0.01) {
			Hex hm = hex_grid(p.xz * floor_scale + vec2(0.11, 0.83), dx.xz * floor_scale, dy.xz * floor_scale, 1.0);
			vec3 floor_tex = hex_albedo(floor_albedo, hm);
			float floor_height_now = hex_blend(floor_height, hm).r;
			vec3 floor_color = floor_tex * mix(moss_tint * vec3(1.15, 0.92, 0.85), moss_tint, mottle) * (0.85 + 0.3 * floor_height_now);
			float m = over(w_moss, floor_height_now, soil_height_now);
			soil_color = mix(soil_color, floor_color, m);
			soil_n = mix(soil_n, hex_normal(floor_normal, hm), m);
			soil_height_now = mix(soil_height_now, floor_height_now, m);
			soil_ao = mix(soil_ao, 0.6 + 0.4 * floor_height_now, m);
		}
		float soil_rough = 0.9;
		// The footpaths: grey granite gravel, trodden in at the middle, its stones meeting the needles at the edges.
		if (path > 0.003) {
			Hex hg = hex_grid(p.xz * gravel_scale + vec2(0.71, 0.07), dx.xz * gravel_scale, dy.xz * gravel_scale, 1.0);
			vec3 gravel_tex = hex_albedo(gravel_albedo, hg);
			float gravel_h = hex_blend(gravel_height, hg).r;
			// (Under a floor: dry, paler grit and sand.)
			vec3 gravel = gravel_tex * gravel_tint * (0.85 + 0.3 * mottle) * mix(vec3(1.0), vec3(1.25, 1.2, 1.12), shelter);
			// Thinner in patches, where the needles and the trodden earth show through.
			float c = over(path * clamp(0.55 + 0.7 * patches, 0.0, 1.0), gravel_h, soil_height_now);
			soil_color = mix(soil_color, gravel, c);
			soil_n = mix(soil_n, hex_normal(gravel_normal, hg), c);
			soil_rough = mix(soil_rough, 0.82, c);
			soil_ao = mix(soil_ao, 0.65 + 0.35 * gravel_h, c);
			soil_height_now = mix(soil_height_now, gravel_h, c);
		}
		soil_color *= 0.88 + 0.24 * mottle;
		// Dry soil under a floor is paler.
		soil_color *= 1.0 + 0.2 * shelter;
		// The rock comes through where its boss stands higher than the floor over it.
		float s = over(soil_mask, soil_height_now * 0.7 + 0.15, rock_height * (1.0 - clearing * 0.5));
		albedo = mix(albedo, soil_color, s);
		normal = normalize(mix(normal, ground_normal(soil_n, n, 1.25), s));
		roughness = mix(roughness, soil_rough, s);
		occlusion = mix(occlusion, soil_ao, s);
		soil_mask = s;
	}

	// Scree at the wall's foot, from above: the wall's gneiss broken down to grit and fines between the stones lying on
	// it (the clutter's), in the stones' own grey, darker in the grit's hollows and in the gaps at each stone's foot.
	float loose = smoothstep(0.2, 0.8, scree + (small.g - 0.5) * 0.4) * (1.0 - soil_mask);
	if (loose > 0.003) {
		Hex hc = hex_grid(p.xz * grit_scale + vec2(0.23, 0.61), dx.xz * grit_scale, dy.xz * grit_scale, 1.0);
		vec3 grit = hex_albedo(gravel_albedo, hc);
		float grit_height = hex_blend(gravel_height, hc).r;
		float grit_light = clamp(luminance(grit) / gravel_mean, 0.3, 2.2);
		// The grit's pieces each a gneiss layer's tone (felsic, mafic or the banded grey between): a mosaic of a few
		// centimetres laid over the photograph's own light and shade, its mean where a piece is under a few pixels.
		vec2 warp_s = (texture(blotches, p.xz * 0.9 + vec2(0.29, 0.41)).rg - 0.5) * 0.6;
		vec3 vs = voronoi(p.xz * stone_scale + warp_s);
		// (A pixel's size on the ground by its area: seen at a slant a pixel is long, but the pieces' edges are many.)
		float spread_s = sqrt(length(dx) * length(dy)) * stone_scale;
		float near_s = 1.0 - smoothstep(0.035, 0.09, spread_s);
		float kind = mix(0.5, vs.y, near_s);
		vec3 piece = mix(mix(vec3(0.72, 0.73, 0.76), vec3(1.0), smoothstep(0.1, 0.5, kind)), vec3(1.32, 1.29, 1.24), smoothstep(0.7, 0.92, kind));
		piece *= mix(vec3(1.0), vec3(1.1, 0.98, 0.86), step(0.93, fract(kind * 13.7)) * near_s);
		loose = over(loose, 0.5 + 0.3 * grit_height, rock_height * 0.8);
		// Patches of paler and darker fines (a stone ground down where it fell), a little warmer where rust stains it.
		vec3 tone = scree_fines * mix(0.7, 1.3, smoothstep(0.2, 0.8, small.r)) * mix(0.85, 1.15, texture(blotches, p.xz * 0.37 + vec2(0.45, 0.15)).g) * mix(vec3(1.0), vec3(1.08, 1.02, 0.94), smoothstep(0.55, 0.85, big.r) * 0.6);
		float gap = 0.0;
		if (scree_rect.z > 0.0) {
			vec2 suv = (p.xz - scree_rect.xy) / scree_rect.zw;
			if (suv.x > 0.0 && suv.y > 0.0 && suv.x < 1.0 && suv.y < 1.0) {
				gap = texture(scree_map, suv).r;
			}
		}
		// The grit's light and shade a little deeper than the photograph's (its hollows hold the dark fines).
		float hollow = 1.0 - smoothstep(0.1, 0.55, grit_height);
		vec3 fines = tone * piece * pow(grit_light, 1.35) * mix(vec3(1.0), grit / max(grit_light * gravel_mean, 0.01), 0.15) * (1.0 - 0.5 * hollow) * (1.0 - scree_gap * gap);
		albedo = mix(albedo, fines, loose);
		normal = normalize(mix(normal, ground_normal(hex_normal(gravel_normal, hc), n, 1.0), loose));
		roughness = mix(roughness, 0.86, loose);
		occlusion *= mix(1.0, (0.6 + 0.4 * grit_height) * (1.0 - 0.45 * gap), loose);
	}

	// Under the plants (the cover map): the heath's carpet over the ground, then the shade at every plant's root.
	if (!loose_rock && cover_rect.z > 0.0) {
		vec2 cuv = (p.xz - cover_rect.xy) / cover_rect.zw;
		if (cuv.x > 0.0 && cuv.y > 0.0 && cuv.x < 1.0 && cuv.y < 1.0) {
			vec4 cover = texture(cover_map, cuv);
			float carpet = cover.g * heath_amount * (1.0 - loose) * smoothstep(0.6, 1.2, p.y - sea_level);
			if (carpet > 0.01) {
				// Its texture: the moss photograph at three times its size reads as crowberry's and lingonberry's dense
				// leafy shoots seen from above, the needle litter's twigs as heather's wiry stems and dead shoots; only
				// their light and shade, in the heath's own colour.
				vec2 hp = p.xz * heath_scale + vec2(0.41, 0.87);
				float leaf_light = clamp(luminance(texture(floor_albedo, hp).rgb) / floor_mean, 0.3, 2.0);
				float leaf_height = texture(floor_height, hp).r;
				float twig_light = clamp(luminance(texture(litter_albedo, p.xz * litter_scale * 1.7 + vec2(0.37, 0.19)).rgb) / litter_mean, 0.35, 2.0);
				float mottle_h = texture(blotches, p.xz * 0.41 + vec2(0.71, 0.33)).g;
				float light_here = mix(leaf_light, twig_light, cover.b * 0.6);
				vec3 duff = mix(heath_crowberry, heath_heather, cover.b) * light_here * (0.8 + 0.4 * mottle_h);
				// Its edge by the shoots' own height (the carpet thins out into the rock or the moss in its own shapes).
				float c = smoothstep(0.12, 0.7, carpet * 1.15 + (leaf_height - 0.5) * 0.35 + (mottle_h - 0.5) * 0.25 - rock_height * 0.15);
				albedo = mix(albedo, duff, c);
				normal = normalize(mix(normal, ground_normal(texture(floor_normal, hp).xyz, n, 1.1), c));
				roughness = mix(roughness, 0.88, c);
				occlusion = mix(occlusion, 0.7 + 0.3 * leaf_height, c);
				moss *= 1.0 - c;
				soil_mask = max(soil_mask, c);
			}
			float shade_here = cover.r;
			albedo = mix(albedo, vec3(luminance(albedo)), shade_here * contact_grey * (1.0 - cover.g)) * (1.0 - contact_dark * shade_here);
			occlusion *= 1.0 - contact_occlusion * shade_here;
		}
	}

	// The shore's zones (research 4.2), on the rock only: black tar lichen from the water to a ragged line, higher where
	// the shore is exposed; patches of orange lichen in a band above it. Under the water, weed.
	float above = p.y - sea_level;
	float bare = (1.0 - soil_mask) * (1.0 - moss);
	// Its line drawn from noises on the ground plane (x, z) only, so it runs on unbroken from one facet of a steep shore
	// to the next (a projection's noise jumped between them, in teeth).
	vec2 shore_big = texture(blotches, p.xz * 0.011).rg;
	vec2 shore_small = texture(blotches, p.xz * 0.09 + vec2(0.37, 0.11)).rg;
	float ragged = texture(blotches, p.xz * 0.45 + vec2(0.07, 0.83)).r;
	// On a steep face only the long, gentle undulations (the ragged fine edge drawn down a cliff reads as teeth); on
	// flatter rock the ragged edge too, lobed across the slab.
	float tar_top = tar_height * (0.7 + 0.7 * shore_big.g) + (shore_small.r - 0.5) * 0.3 + (ragged - 0.5) * 0.3 * (1.0 - steep);
	float tar_band = (1.0 - smoothstep(tar_top - 0.06 - 0.08 * steep, tar_top + 0.04, above)) * smoothstep(-0.08, 0.02, above) * bare;
	albedo = mix(albedo, tar * (0.8 + 0.4 * shade), tar_band * 0.92);
	roughness = mix(roughness, 0.75, tar_band);
	float orange_band = smoothstep(tar_top, tar_top + 0.12, above) * (1.0 - smoothstep(tar_top + 0.5, tar_top + 1.2, above));
	float speck = texture(blotches, flat_p * 0.7 + vec2(0.61, 0.13)).g;
	float orange = orange_band * smoothstep(0.62, 0.72, speck * 0.6 + crust * 0.45) * smoothstep(0.4, 0.6, shore_small.g) * orange_amount * bare;
	albedo = mix(albedo, orange_lichen * (0.7 + 0.6 * crust), orange);

	// Wet: the whole of the rock a little (it has rained), more in the cliff's seeps and its gullies, a thin splash
	// band right over the sea (its edge ragged by the rock's own relief), and the falls' spray most of all. Running wet
	// is dark and glossy, never a mirror; the tar lichen stays matte.
	float splash = 1.0 - smoothstep(0.0, splash_height * 0.3 * (0.6 + 0.8 * shore_small.r), above);
	float seep_noise = texture(blotches, vec2(along_face * 0.05, p.y * 0.004)).r;
	float seep = cliff * steep * smoothstep(0.56, 0.76, seep_noise) * (0.6 + 0.4 * crevice);
	// Dark wet streaks a metre or two wide running down the wall below where water seeps out (in patches along it),
	// each fading out partway down as the water spreads and dries, inside a broader damp stain that carries the streak
	// from a distance (it darkens the rock without the running water's gloss).
	float stain = 0.0;
	if (cliff > 0.5) {
		float streaks = texture(blotches, vec2(along_face * 0.33, p.y * 0.0085) + vec2(0.41, 0.09)).g;
		float where = texture(blotches, vec2(along_face * 0.021, p.y * 0.0016) + vec2(0.83, 0.37)).r;
		float fade = texture(blotches, vec2(along_face * 0.33, p.y * 0.03) + vec2(0.17, 0.77)).r;
		float patchy = smoothstep(0.4, 0.66, where) * cliff * steep;
		seep = max(seep, patchy * smoothstep(0.57, 0.76, streaks) * smoothstep(0.22, 0.58, fade));
		float broad = texture(blotches, vec2(along_face * 0.12, p.y * 0.004) + vec2(0.29, 0.53)).g;
		stain = patchy * smoothstep(0.5, 0.72, broad * 0.6 + streaks * 0.5) * smoothstep(0.1, 0.5, fade);
	}
	// Damp: the skerries' bare tops dry first (polished, sloping), the hollows and the wall stay wetter.
	float damp = nordic_wetness(wetness, 0.85) * (1.0 - soil_mask * 0.6) * (1.0 - moss * 0.6) * (1.0 + cliff * 0.3) * mix(1.0, 0.8, stoss * up) * (1.0 - 0.9 * shelter);
	damp = clamp(damp + cavity * 0.3 + seam * 0.45 * (1.0 - soil_mask), 0.0, 1.0);
	float running = clamp(max(seep, max(splash, spray * 0.95)), 0.0, 1.0);
	float wet = clamp(max(damp, running), 0.0, 1.0);
	albedo *= mix(1.0, 0.52, wet * (1.0 - moss * 0.4) * (1.0 - tar_band * 0.6));
	albedo *= 1.0 - 0.3 * stain * (1.0 - moss * 0.5);
	roughness = mix(roughness, 0.42, damp * (1.0 - moss) * (1.0 - tar_band));
	roughness = mix(roughness, mix(0.4, 0.58, moss), running * (1.0 - tar_band * 0.7));
	// Water running down the wall in a film catches the sky: the streaks shine.
	roughness = mix(roughness, 0.24, seep * 0.85 * (1.0 - moss));
	float weedy = 1.0 - smoothstep(-0.45, 0.0, above + (shore_small.g - 0.5) * 0.3);
	// Under the water: no lichen or dry moss; pale granite and dark weed in patches of every size, so the shallows are
	// mottled (02: submerged slabs and boulders) rather than one even band round each island.
	float bed = smoothstep(0.35, 0.65, big.g * 0.6 + small.r * 0.55 + (shade - 1.0) * 0.08);
	vec3 bed_color = mix(moss_dark * 1.2 + vec3(0.006, 0.006, 0.0), rock * weed * 0.8, bed);
	albedo = mix(albedo, bed_color, weedy);
	roughness = mix(roughness, 0.5, weedy);

	// Deep in a loose rock's crack or parting: dark, and lit by little of the sky.
	albedo *= mix(1.0, cavity_albedo, cavity) * block_shade;
	occlusion *= mix(1.0, cavity_occlusion, cavity);

	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness, 0.08, 1.0);
	SPECULAR = 0.5 * (1.0 - 0.6 * cavity);
	AO = occlusion * mix(1.0, 0.55, clamp(crevice, 0.0, 1.0) * (1.0 - moss * 0.5)) * mix(1.0, 0.7, shelter);
	AO_LIGHT_AFFECT = 0.3;
	if (on_map) {
		// The lighting normal through the model's normal matrix, not its transform: a map piece squashed to a share
		// of its height (the relief at the table's end) is lit as the low slope it is, not as the cliff it was; its
		// rock, moss and wet bands were chosen from the world's own normal above.
		normal = normalize(MODEL_NORMAL_MATRIX * normal);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
}
