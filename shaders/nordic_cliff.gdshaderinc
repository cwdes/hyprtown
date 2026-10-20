// The fjord's wall (scripts/nordic/fjord.gd) and the sculpted gneiss laid on it and at its foot (scripts/nordic/
// cliff_rock.gd): banded grey gneiss, dark and often wet (DECISIONS 110), as the walls of a Norwegian fjord are seen from
// a boat and from a path cut along them (docs/research/materials_vegetation.md 4.1; DECISIONS 92, 95, 125):
//
//   - the grain: a photographed jointed cliff face (marble_cliff_03: blocks, sheeting joints, cracks) as light and shade,
//     turned to dip with the layers;
//   - foliation: light felsic and dark mafic layers in packages, folded, swelling and pinching out into lenses, a few
//     centimetres to a couple of metres thick;
//   - joints: sheeting joints along the layers' packages and cross joints nearly upright between them cut the face into
//     blocks a few paces across, each block's face flatter than the grid's swell, turned a little its own way and of its
//     own tone; up close each joint is a dark crack with a lit lip over it and, where the block over it juts out, its
//     shadow under it;
//   - water: the rain gathers on the benches and in the gullies and runs down the face below them (fjord.gd's runoff),
//     staining the rock in black streaks (cyanobacteria) with a wet, glossy core where it is running; an overhang throws
//     it clear, so under the lip the rock is dry, paler and shaded; the falls' spray soaks the rock round them, slimy
//     black where it is heaviest and moss in cushions and tongues where it settles;
//   - lichen: grey crusts mottling the dry, open rock in colonies, dark rock tripe in patches, none where water runs;
//   - moss and soil on the ledges and in the crevices; and a few rockfall scars, paler, rust-stained, freshly broken.
//
// It is one shader in two forms (each a .gdshader that defines what it is and includes this):
//   nordic_cliff.gdshader      the wall's face: COLOR r crevices, g soil on the benches, b the overcast sun it sees, a 1;
//                              UV x the dusk sun it sees, y the falls' spray; UV2 x the water running down it, y an
//                              overhang's shelter. It receives no shadow maps (Ultra's soft sun filter was most of its
//                              cost: about 0.9 ms of the views facing it); the sun stands behind the cliff in every light,
//                              and what of the face sees it is traced at the bake (fjord.gd's sun_seen()), so light()
//                              takes the sun only that far and the lamps unshadowed;
//   nordic_cliff_kit.gdshader  (CLIFF_KIT) the sculpted pieces and the scree's stones: UV their cell of a baked atlas
//                              (normal; occlusion, curvature, cavity), with tangents (use_atlas false: a chip's own flat
//                              faces); COLOR r moss, b running water, a the spray. Lit and shadowed as usual.
// Its detail fades with distance (detail_near to detail_far): past it only what can be seen from across the water is
// drawn (the layers, the blocks' tones, the streaks, the lichen's share, the moss, the large cracks).
#ifdef CLIFF_KIT
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
#else
render_mode blend_mix, depth_draw_opaque, cull_back, shadows_disabled;
#endif

#include "res://shaders/nordic_weather.gdshaderinc"

// A jointed cliff face (Poly Haven marble_cliff_03, about 4.5 m): its blocks, sheeting joints and cracks, as light and
// shade (its own colour, a warm limestone, is left out), turned to dip with the layers.
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_arm : hint_default_white, filter_linear_mipmap, repeat_enable;
// An aerial scan of a mossy granite wall (aerial_rocks_02): the big blocks' light and shade, and moss, from afar.
uniform sampler2D macro_albedo : source_color, filter_linear_mipmap, repeat_enable;
// Moss (ambientCG Moss001) and fallen needles (forest_leaves_04) on the ledges.
uniform sampler2D moss_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D moss_height : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D litter_albedo : source_color, filter_linear_mipmap, repeat_enable;
// A seamless noise (scripts/nordic/materials.gd): r and g large and small blotches.
uniform sampler2D blotches : hint_default_white, filter_linear_mipmap, repeat_enable;
#ifdef CLIFF_KIT
uniform sampler2D atlas_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D atlas_ao : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform float atlas_green = 1.0;
// False for the scree's chips, which have no atlas of their own (UV zero): their flat faces as they are.
uniform bool use_atlas = true;
uniform float atlas_strength = 1.0;
uniform float cavity_albedo = 0.35;
uniform float cavity_occlusion = 0.25;
uniform float edge_wear = 0.18;
#endif

uniform float rock_scale = 0.22;         // marble_cliff_03, about 4.5 m
uniform float rock_scale_large = 0.065;  // the same face three and a half times larger: the big blocks
uniform float macro_scale = 0.034;       // the scanned wall's blocks, about 30 m
uniform float moss_scale = 1.6;          // Moss001, 0.45 m
uniform float litter_scale = 0.62;       // forest_leaves_04, 1.5 m
// The gneiss (linear albedo, dry): its dark mafic layers, its middle grey and its pale felsic layers; the photographs'
// own means (so their light and shade sit round 1).
uniform vec3 mafic = vec3(0.06, 0.063, 0.069);
uniform vec3 gneiss = vec3(0.12, 0.123, 0.129);
uniform vec3 felsic = vec3(0.24, 0.234, 0.226);
uniform float rock_mean = 0.244;
uniform float macro_mean = 0.131;
// The layers: their pole (the foliation dips gently along the wall and into it), spacing of the broad ones (m), how
// much of the rock is in pale and dark layers.
uniform vec3 foliation = vec3(0.12, 0.96, 0.25);
uniform float layer_spacing = 3.1;
uniform float felsic_share = 0.32;
uniform float mafic_share = 0.3;
// The joints: the cross joints' spacing along the face, the sheeting joints' along the layers (m), how much each
// block's face is turned and how much its tone differs.
uniform vec2 block_size = vec2(3.2, 1.9);
uniform float block_turn = 0.32;
uniform float block_tone = 0.2;
// The lichens: grey crusts (research 4.2) and dark rock tripe.
uniform vec3 crust_lichen = vec3(0.21, 0.22, 0.19);
uniform vec3 tripe = vec3(0.028, 0.024, 0.02);
uniform float lichen_amount = 1.0;
// Black streaks under the runoff; the wet slime in the falls' heaviest spray.
uniform vec3 streak_color = vec3(0.016, 0.017, 0.016);
uniform vec3 slime = vec3(0.012, 0.018, 0.009);
// Moss: the photograph drawn toward an olive green (as nordic_rock.gdshader's), and its colour from afar.
uniform vec3 moss_tint = vec3(0.26, 0.33, 0.2);
uniform vec3 moss_far = vec3(0.062, 0.078, 0.025);   // Moss001's mean x moss_tint: the moss from afar as it is near
uniform vec3 litter_tint = vec3(0.5, 0.56, 0.66);
// A rockfall scar: freshly broken rock, paler and rust-stained.
uniform vec3 scar_tint = vec3(1.55, 1.42, 1.25);
uniform float scars = 1.0;
// How wet (scripts/nordic/light.gd sets it for each light): darker, glossier rock.
uniform float wetness : hint_range(0.0, 1.0) = 0.6;
uniform float sea_level = 0.0;
uniform float normal_strength = 0.55;
// Where the detail (the photographed grain and its normals, the joints' lips, the lichens' rosettes, the moss's own
// cushions) fades out (m from the eye): beyond detail_far only the cheap far form is drawn.
uniform float detail_near = 180.0;
uniform float detail_far = 360.0;
// How much a sheer step between the grid's rows is lit as its own triangle rather than the smoothed face.
uniform float face_lit = 0.0;
// How much an overhang's underside is calmed to one broad face (its creases and the relief over them).
uniform float overhang_calm = 0.75;

// The Mason's map table (scripts/nordic/world_map.gd), as shaders/nordic_rock.gdshader's: the world's own wall drawn
// again in miniature, projected where its vertex is in the world, cut at the table's edge and the model's base.
uniform bool on_map = false;
uniform vec4 map_area = vec4(0.0);
uniform vec2 map_heights = vec2(-8.0, 1000.0);
uniform float map_scale = 1.0;

varying vec3 world_position;
varying vec3 world_normal;
// How much of the sun the face sees here in this light (fjord.gd's sun_seen(), baked per vertex: COLOR b overcast, UV
// x dusk).
varying float sun_seen;
uniform float sun_light = 0.0;
#ifdef CLIFF_KIT
varying vec3 world_tangent;
varying vec3 world_binormal;
#endif

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	if (on_map) {
		world_position = VERTEX;
		world_normal = normalize(NORMAL);
	}
	sun_seen = mix(COLOR.b, UV.x, sun_light);
#ifdef CLIFF_KIT
	if (use_atlas && on_map) {
		world_tangent = normalize(TANGENT);
		world_binormal = normalize(BINORMAL);
	} else if (use_atlas) {
		world_tangent = normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz);
		world_binormal = normalize((MODEL_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	} else {
		world_tangent = vec3(1.0, 0.0, 0.0);
		world_binormal = vec3(0.0, 0.0, 1.0);
	}
#endif
}

float cell_hash(vec2 c) {
	return fract(sin(dot(c, vec2(12.9898, 78.233))) * 43758.5453);
}

vec2 cell_hash2(vec2 c) {
	return fract(sin(vec2(dot(c, vec2(127.1, 311.7)), dot(c, vec2(269.5, 183.3)))) * 43758.5453);
}

float luminance(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

// The two projections a surface faces most (0: along x, the yz plane; 1: from above; 2: along z), as Quilez's biplanar
// mapping, sharpened so the faces of a wall take one projection.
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
	w = pow(w, vec2(2.5));
	float total = max(w.x + w.y, 0.0001);
	q.wa = w.x / total;
	q.wb = w.y / total;
	return q;
}

// The projections' frames: a face's plane turned so the photograph's grain lies along the layers (they dip `dip`
// along the face) and drawn out along them; from above, as it lies.
const float DIP_C = 0.966;
const float DIP_S = 0.259;
const float DRAWN = 1.15;

vec2 project(vec3 p, int axis) {
	if (axis == 1) {
		return p.xz;
	}
	vec2 f = axis == 0 ? p.zy : p.xy;
	return vec2(f.x * DIP_C + f.y * DIP_S, (f.y * DIP_C - f.x * DIP_S) * DRAWN);
}

// A tangent-space normal map's slope (OpenGL), turned back from the frame project() drew it in, as a world normal
// about n (the whiteout blend).
vec3 to_world(vec3 t, vec3 n, int axis, float strength) {
	t = t * 2.0 - 1.0;
	t.xy *= strength;
	if (axis != 1) {
		t.xy = vec2(t.x * DIP_C - t.y * DIP_S, t.x * DIP_S + t.y * DIP_C);
	}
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

vec4 planar(sampler2D tex, vec3 p, vec3 dx, vec3 dy, int axis, float scale, vec2 shift) {
	return textureGrad(tex, project(p, axis) * scale + shift, project(dx, axis) * scale, project(dy, axis) * scale);
}

vec4 biplanar(sampler2D tex, vec3 p, vec3 dx, vec3 dy, Planes q, float scale, vec2 shift) {
	vec4 a = planar(tex, p, dx, dy, q.a, scale, shift);
	if (q.wb < 0.01) {
		return a;
	}
	return a * q.wa + planar(tex, p, dx, dy, q.b, scale, shift) * q.wb;
}

vec3 biplanar_normal(sampler2D tex, vec3 p, vec3 dx, vec3 dy, vec3 n, Planes q, float scale, vec2 shift, float strength) {
	vec3 a = to_world(planar(tex, p, dx, dy, q.a, scale, shift).xyz, n, q.a, strength);
	if (q.wb < 0.01) {
		return normalize(a);
	}
	vec3 b = to_world(planar(tex, p, dx, dy, q.b, scale, shift).xyz, n, q.b, strength);
	return normalize(a * q.wa + b * q.wb);
}

// A filtered line: 1 on a crack `width` wide at distance d (m), its energy spread over the pixel's footprint.
float line(float d, float width, float footprint) {
	float f = max(footprint, 0.0005);
	return smoothstep(width + f, max(width - f, 0.0), d) * min(1.0, (2.0 * width + 0.002) / f);
}

void fragment() {
	vec3 p = world_position;
	if (on_map && (p.x < map_area.x || p.z < map_area.y || p.x > map_area.z || p.z > map_area.w || p.y < map_heights.x || p.y > map_heights.y)) {
		discard;
	}
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 n = normalize(world_normal);
	float eye_distance = length(VERTEX) / map_scale;
	float footprint = max(length(dx), length(dy));
	// How much of the near detail is drawn (1 near, 0 past detail_far).
	float detail = 1.0 - smoothstep(detail_near, detail_far, eye_distance);
	vec3 face = normalize(cross(dy, dx));
	face *= sign(dot(face, n) + 0.0001);
#ifdef CLIFF_KIT
	// The kit's own baked maps: its relief as its normal, its occlusion, curvature and cavity.
	float baked_occlusion = 1.0;
	float curvature = 0.5;
	float cavity = 0.0;
	if (use_atlas) {
		vec3 atlas = texture(atlas_ao, UV).rgb;
		baked_occlusion = atlas.r;
		curvature = atlas.g;
		cavity = atlas.b;
		vec2 slope = (texture(atlas_normal, UV).xy * 2.0 - 1.0) * vec2(1.0, atlas_green) * atlas_strength;
		vec3 tb = normalize(world_tangent - n * dot(n, world_tangent));
		vec3 bb = normalize(world_binormal - n * dot(n, world_binormal));
		n = normalize(tb * slope.x + bb * slope.y + n * sqrt(max(0.0, 1.0 - dot(slope, slope))));
	}
	vec3 pn = normalize(world_normal);
	float crevice = COLOR.r;
	float soil = 0.0;
	float runoff = COLOR.b;
	float shelter = 0.0;
	float spray = COLOR.a;
	float blocks_drawn = 0.0;
#else
	// The wall's grid is half a metre: where a drawn triangle turns well away from its smoothed normal (a block's
	// step, an overhang's underside) the projection follows the triangle, so the photograph is never smeared across it,
	// and a sheer step is lit as the facet it is.
	float facet = smoothstep(0.08, 0.3, 1.0 - dot(face, n));
	vec3 pn = normalize(mix(n, face, facet));
	n = normalize(mix(n, face, smoothstep(0.2, 0.45, 1.0 - dot(face, n)) * face_lit));
	float baked_occlusion = 1.0;
	float curvature = 0.5;
	float cavity = 0.0;
	float crevice = COLOR.r;
	float soil = COLOR.g;
	float runoff = UV2.x;
	float shelter = UV2.y;
	float spray = UV.y;
	float blocks_drawn = 1.0;
#endif
	float up = clamp(n.y, 0.0, 1.0);
	float steep = 1.0 - smoothstep(0.45, 0.8, up);
	float under = smoothstep(-0.08, -0.55, n.y);
	Planes q = planes(pn);
	// The face's own plane: along the face (z where it faces east or west, x where north or south) and up it.
	bool east = abs(pn.x) >= abs(pn.z);
	float along = east ? p.z : p.x;
	vec2 on_face = vec2(along, p.y);
	vec2 flat_p = q.a == 1 ? p.xz : on_face;

	// ---- the layers (foliation) ----------------------------------------------------------------------------------
	// The layers' level: their plane, folded over tens of metres and buckled gently over a few.
	vec2 fold = texture(blotches, p.xz * 0.0045 + vec2(0.31, 0.77)).rg - 0.5;
	vec2 buckle = texture(blotches, on_face * vec2(0.008, 0.014) + vec2(0.62, 0.18)).rg - 0.5;
	float level = dot(p, normalize(foliation)) + fold.x * 14.0 + fold.y * 6.0 + buckle.x * 1.2;
	// How far a pixel reaches across the layers (m), so a layer thinner than that is drawn as its share.
	float across_layers = max(abs(dot(dx, normalize(foliation))), abs(dot(dy, normalize(foliation)))) + 0.002;
	// Packages of layers a couple of metres thick, each mostly pale, mostly dark or mixed, and within each the layers
	// themselves, a few to forty centimetres, each its own tone: their widths uneven, swelling and pinching out along
	// the face into lenses, their edges a little diffuse.
	float t1 = level / layer_spacing;
	float i1 = floor(t1);
	float package = cell_hash(vec2(i1, 1.7));
	float lens = texture(blotches, vec2(along * 0.045, level * 0.09) + vec2(0.37, 0.83)).g - 0.5;
	float thickness = 0.14 + 0.3 * cell_hash(vec2(i1, 2.9));
	float t2 = (level + lens * 0.5 + (texture(blotches, vec2(level * 0.21, 0.13)).r - 0.5) * 0.8) / thickness + package * 7.0;
	float i2 = floor(t2);
	float f2 = t2 - i2;
	float h2 = cell_hash(vec2(i2, 3.1));
	float h2_next = cell_hash(vec2(i2 + 1.0, 3.1));
	float soft = clamp(across_layers / thickness, 0.001, 1.0);
	float edge = max(soft, 0.12);
	float h_layer = mix(h2, h2_next, smoothstep(1.0 - edge, 1.0, f2));
	// Too thin to see from here: the package's own mixture.
	float unseen = smoothstep(0.25, 0.6, soft);
	h_layer = mix(h_layer, 0.5, unseen);
	float layer = clamp(package * 0.62 + (h_layer - 0.5) * 0.5 + lens * 0.35 + 0.19, 0.0, 1.0);
	float pale = smoothstep(1.0 - felsic_share - 0.07, 1.0 - felsic_share + 0.07, layer);
	float dark = smoothstep(mafic_share + 0.07, mafic_share - 0.07, layer);
	vec3 rock = mix(mix(gneiss, felsic, pale), mafic, dark);
	// The layers' own thin seams (mica-rich partings), a little darker, up close.
	rock *= 1.0 - 0.18 * (1.0 - unseen) * (1.0 - smoothstep(0.0, edge * 0.6, min(f2, 1.0 - f2))) * step(0.55, h2);
	// Broad weathering over tens of metres (the old band of DECISIONS 92, gentler now the layers carry the face).
	float weather_band = texture(blotches, vec2(along * 0.0045, p.y * 0.0021) + vec2(0.71, 0.23)).g;
	rock *= mix(0.78, 1.25, smoothstep(0.25, 0.8, weather_band));

	// ---- the joints -----------------------------------------------------------------------------------------------
	// Cross joints nearly upright every few metres along the face, sheeting joints along the layers between them, each
	// column's sheets its own; each block's face a little turned and of its own tone. Not on what faces up (a ledge).
	float onwall = blocks_drawn * steep;
	float block_shade = 1.0;
	float joint_crack = 0.0;
	float lip = 0.0;
	float overhang_shadow = 0.0;
	if (onwall > 0.0) {
		float wobble = texture(blotches, on_face * vec2(0.05, 0.11) + vec2(0.13, 0.41)).r - 0.5;
		float u = (along + wobble * 1.2) / block_size.x;
		float column = floor(u);
		float fu = u - column;
		// The sheeting joints open along the layers' packages, so they run on along the face across the cross joints.
		float spacing = layer_spacing;
		float v = t1;
		float row = floor(v);
		float fv = v - row;
		vec2 id = vec2(column, row);
		float h = cell_hash(id);
		block_shade = mix(1.0, 1.0 - block_tone + 2.0 * block_tone * h, onwall);
		// The block's face turned a little (across the face and up or down), so each reads as its own facet.
		vec3 across = east ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
		vec3 tilt = across * (cell_hash(id + 17.0) - 0.5) * block_turn + vec3(0.0, 1.0, 0.0) * (cell_hash(id + 31.0) - 0.5) * block_turn;
		// Cut by upright joints, a block's face is flatter and steeper than the grid's smooth swell: drawn toward the
		// upright plane it faces (not an overhang's underside, which stays as it is).
		vec3 upright = normalize(vec3(n.x, 0.0, n.z) + vec3(0.0001));
		n = normalize(mix(n, upright, 0.35 * onwall * (1.0 - under)) + tilt * onwall);
		if (detail > 0.0) {
			// The cracks: some joints die out; a sheeting joint where the block over it juts out casts a shadow band
			// under it, and its lip over the crack catches the sky.
			float d_cross = min(fu, 1.0 - fu) * block_size.x;
			float d_sheet = min(fv, 1.0 - fv) * spacing;
			float keep_cross = step(0.45, cell_hash(vec2(floor(u + 0.5), row) + 0.37));
			float keep_lower = step(0.5, cell_hash(vec2(column, row) + 0.71));
			float keep_upper = step(0.5, cell_hash(vec2(column, row + 1.0) + 0.71));
			float keep_sheet = fv < 0.5 ? keep_lower : keep_upper;
			float width = 0.004 + 0.008 * cell_hash(vec2(column, floor(v + 0.5)) + 5.0);
			joint_crack = max(line(d_cross, width, footprint) * keep_cross, line(d_sheet, width * 1.2, footprint) * keep_sheet) * detail * onwall;
			float juts = step(0.45, cell_hash(vec2(column, row + 1.0) + 0.53)) * keep_upper;
			float below = (1.0 - fv) * spacing;   // metres under the sheeting joint over this block
			float above = fv * spacing;           // metres over the joint under it
			float reach = 0.06 + 0.22 * cell_hash(vec2(column, row + 1.0) + 2.9);
			overhang_shadow = (1.0 - smoothstep(0.0, reach, below)) * juts * detail * onwall;
			lip = (1.0 - smoothstep(0.0, 0.035, above - width)) * step(width, above) * keep_lower * detail * onwall;
			vec3 up_v = vec3(0.0, 1.0, 0.0);
			n = normalize(n - up_v * overhang_shadow * 0.9 + up_v * lip * 0.7);
		}
	}

	// ---- the photographed grain, near; its large cracks everywhere ----------------------------------------------------
	float shade = 1.0;
	// (Past the detail: the grain's own means, so the rock from afar is lit as it is near: marble_cliff_03's arm r 0.81, g 0.87.)
	float roughness = 0.93;
	float occlusion = 0.85;
	float rock_height = 0.5;
	vec3 normal = n;
	if (detail > 0.0) {
		vec3 cracks = biplanar(rock_albedo, p, dx, dy, q, rock_scale, vec2(0.0)).rgb;
		shade = clamp(luminance(cracks) / rock_mean, 0.25, 1.7);
		shade = mix(1.0, shade, 0.8 * detail);
		vec3 grain_normal = biplanar_normal(rock_normal, p, dx, dy, n, q, rock_scale, vec2(0.0), normal_strength * detail);
		vec3 arm = planar(rock_arm, p, dx, dy, q.a, rock_scale, vec2(0.0)).rgb;
		normal = grain_normal;
		roughness = mix(roughness, mix(0.62, 0.98, arm.g), detail);
		occlusion = mix(0.85, mix(1.0, arm.r, 0.8), detail);
		rock_height = mix(0.5, clamp(0.7 * smoothstep(0.6, 0.99, arm.r) + 0.3 * clamp(shade * 0.5, 0.0, 1.0), 0.0, 1.0), detail);
	}
	{
		int axis = q.a;
		vec3 large = planar(rock_normal, p, dx, dy, axis, rock_scale_large, vec2(0.41, 0.73)).xyz;
		normal = normalize(normal + to_world(large, n, axis, normal_strength * 0.75) - n);
		float large_ao = planar(rock_arm, p, dx, dy, axis, rock_scale_large, vec2(0.41, 0.73)).r;
		occlusion *= mix(1.0, large_ao, 0.55);
		rock *= mix(1.0, smoothstep(0.2, 0.9, large_ao), 0.3);
		rock_height = clamp(rock_height * 0.8 + (large_ao - 0.7) * 0.5, 0.0, 1.0);
	}
	// An overhang's underside (the wall's, not a sculpted piece's: DECISIONS 133): the half-metre grid swells and
	// creases there, and the photograph's relief laid over that read as crumpled foil over the stair's middle flight.
	// Lit as one broad face turned down and out, with a third of the relief, and matte (dry rock out of the rain).
	float underside = 0.0;
#ifndef CLIFF_KIT
	underside = smoothstep(-0.1, -0.5, normalize(world_normal).y) * overhang_calm;
	if (underside > 0.0) {
		vec3 out_h = normalize(vec3(world_normal.x, 0.0, world_normal.z) + vec3(0.0001, 0.0, 0.0));
		vec3 broad = normalize(out_h * 0.75 + vec3(0.0, -0.66, 0.0));
		normal = normalize(mix(normal, normalize(broad + (normal - n) * 0.35), underside));
	}
#endif
	rock *= shade * block_shade;
	// The cracks dark, the lips a little paler, the shadow under a jutting block.
	rock *= (1.0 - 0.7 * joint_crack) * (1.0 + 0.35 * lip) * (1.0 - 0.45 * overhang_shadow);
	occlusion *= (1.0 - 0.6 * joint_crack) * (1.0 - 0.5 * overhang_shadow);

	// From afar: the scanned wall's big blocks' light and shade, and its moss.
	vec3 macro = planar(macro_albedo, p, dx, dy, q.a, macro_scale, vec2(0.17, 0.53)).rgb;
	float moss_macro = clamp((macro.g - max(macro.r, macro.b)) * 9.0, 0.0, 1.0);
	rock *= mix(1.0, clamp(luminance(macro) / macro_mean, 0.5, 1.5), 0.75 * (1.0 - moss_macro * 0.7));

	// ---- rockfall scars ---------------------------------------------------------------------------------------------
	// A few places where blocks fell not long ago: paler, rust-stained rock, sharp-edged, no lichen or streaks yet.
	float scar = 0.0;
#ifndef CLIFF_KIT
	{
		float where = texture(blotches, on_face * 0.0105 + vec2(0.57, 0.33)).r;
		float edge = texture(blotches, on_face * 0.09 + vec2(0.21, 0.66)).g;
		float s = where + (edge - 0.5) * 0.12;
		scar = smoothstep(0.735, 0.75, s) * steep * scars * smoothstep(4.0, 9.0, p.y);
		// The scar's rim: a dark broken edge.
		float rim = smoothstep(0.715, 0.735, s) * (1.0 - smoothstep(0.735, 0.75, s)) * steep * scars * smoothstep(4.0, 9.0, p.y);
		float rust = texture(blotches, on_face * 0.21 + vec2(0.8, 0.15)).r;
		rock = mix(rock, rock * scar_tint * mix(vec3(1.0), vec3(1.1, 0.95, 0.8), smoothstep(0.45, 0.8, rust)), scar);
		rock *= 1.0 - 0.45 * rim;
	}
#endif
#ifdef CLIFF_KIT
	// The kit's arrises a little paler where it was knocked, its hollows darker.
	rock *= (1.0 + edge_wear * smoothstep(0.56, 0.85, curvature)) * (1.0 - 0.3 * smoothstep(0.46, 0.2, curvature));
#endif

	// ---- water ------------------------------------------------------------------------------------------------------
	// Black streaks where water runs down from the benches and the gullies (runoff), narrow and broad, fading as they go
	// down; a running, glossy core in some of them; dry under an overhang.
	float rain = clamp(nordic_weather.x, 0.0, 1.0);
	vec2 streak_p = vec2(along * 0.36, p.y * 0.012);
	float streaks = texture(blotches, streak_p + vec2(0.41, 0.09)).g;
	float broad_streak = texture(blotches, vec2(along * 0.07, p.y * 0.005) + vec2(0.29, 0.53)).r;
	float flowing = runoff * (0.55 + 0.6 * broad_streak) + (broad_streak - 0.62) * 0.9 * steep;
	float stain = smoothstep(0.35, 0.75, streaks * 0.55 + flowing) * steep * (1.0 - shelter) * (1.0 - scar * 0.8);
	float running = smoothstep(0.62, 0.86, streaks * 0.4 + flowing * 0.9 + rain * 0.25) * steep * (1.0 - shelter);
	running = max(running, spray * 0.95);
	// Damp everywhere but under an overhang (the wall is wetter than the islands' tops).
	float damp = nordic_wetness(wetness, 0.9) * (1.0 - 0.85 * shelter) * (1.0 - 0.7 * under);
	damp = clamp(damp + cavity * 0.3 + crevice * 0.2, 0.0, 1.0);

	// ---- lichen -----------------------------------------------------------------------------------------------------
	// Grey crusts mottling the dry open rock in colonies, dark rock tripe in patches on the steep faces; none where water
	// runs, under an overhang, on a fresh scar, or in the spray.
	vec3 albedo = rock;
	float lichen = 0.0;
	{
		float colonies = texture(blotches, flat_p * 0.19 + vec2(0.2, 0.8)).g * 0.75 + texture(blotches, flat_p * 0.031 + vec2(0.7, 0.1)).r * 0.6;
		float dry = (1.0 - stain) * (1.0 - running) * (1.0 - shelter * 0.8) * (1.0 - scar) * (1.0 - under) * (1.0 - crevice * 0.7);
		float grey = smoothstep(0.66, 0.82, colonies + up * 0.15 + p.y * 0.0015) * dry * lichen_amount;
		float rosettes = 0.55;
		if (detail > 0.0 && footprint < 0.05) {
			// Up close each crust a rosette of its own, a few to twenty centimetres across.
			vec2 c = flat_p * 5.0 + (texture(blotches, flat_p * 1.3 + vec2(0.11, 0.57)).rg - 0.5) * 0.9;
			vec2 cell = floor(c);
			vec2 f = c - cell;
			float best = 8.0;
			float id = 0.0;
			for (int j = -1; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec2 g = vec2(float(i), float(j));
					vec2 r = g + 0.15 + 0.7 * cell_hash2(cell + g) - f;
					float d = dot(r, r);
					if (d < best) {
						best = d;
						id = cell_hash(cell + g + 0.71);
					}
				}
			}
			float radius = mix(0.18, 0.5, fract(id * 7.3));
			float spot = (1.0 - smoothstep(radius * 0.75, radius, sqrt(best))) * step(0.25, id);
			rosettes = mix(rosettes, spot, detail * smoothstep(0.05, 0.02, footprint));
		}
		grey = clamp(grey * rosettes * 1.8, 0.0, 1.0);
		float tripe_where = smoothstep(0.62, 0.78, texture(blotches, flat_p * 0.45 + vec2(0.35, 0.05)).g + broad_streak * 0.2) * steep * (1.0 - running) * (1.0 - scar) * (1.0 - under);
		vec3 crust = crust_lichen * (0.82 + 0.36 * texture(blotches, flat_p * 0.9 + vec2(0.5, 0.5)).r);
		albedo = mix(albedo, crust, grey);
		albedo = mix(albedo, tripe, tripe_where * 0.75);
		lichen = max(grey, tripe_where * 0.75);
	}
	// The black streaks over it all.
	albedo = mix(albedo, streak_color * (0.8 + 0.5 * shade), stain * 0.62);
	// Under an overhang: dry, dusty and a little paler, out of the sky.
	albedo *= mix(vec3(1.0), vec3(1.1, 1.07, 1.03), shelter * (1.0 - running));

	// ---- moss and soil ----------------------------------------------------------------------------------------------
	// On the ledges, in the crevices and hollows, where the scanned wall has it, beside the runoff where it leaves a
	// bench, and in a thick band where the falls' spray settles; in the heaviest spray black slime instead.
	float ledge = smoothstep(0.45, 0.85, up);
	// The spray's moss grows in cushions and tongues down the rock, thickest on what juts out into the spray, never one
	// even band.
	float spray_patches = texture(blotches, on_face * vec2(0.09, 0.05) + vec2(0.15, 0.62)).g + texture(blotches, on_face * 0.5 + vec2(0.3, 0.1)).r * 0.4;
	float spray_band = smoothstep(0.15, 0.4, spray) * (1.0 - smoothstep(0.75, 0.95, spray)) * smoothstep(0.55, 0.85, spray_patches + crevice * 0.3 + up * 0.3);
	float moss_cover = ledge * 1.1 + crevice * 0.9 + moss_macro * 0.9 + soil * 1.6 + runoff * 0.35 * steep
		+ spray_band * 1.1 * (1.0 - under) + joint_crack * 0.6 * smoothstep(0.5, 0.7, broad_streak + runoff);
	moss_cover *= (1.0 - shelter * 0.7) * (1.0 - scar) * smoothstep(0.6, 2.0, p.y - sea_level) * (1.0 - under * 0.8);
	moss_cover = clamp(moss_cover - 0.25 + (texture(blotches, flat_p * 0.12 + vec2(0.9, 0.3)).g - 0.5) * 0.6, 0.0, 1.0);
	float moss = 0.0;
	if (moss_cover > 0.003) {
		float cushion = 0.5;
		vec3 moss_color = moss_far * (0.75 + 0.5 * texture(blotches, flat_p * 0.3 + vec2(0.4, 0.2)).r);
		// Soaked moss in the spray: darker and more saturated.
		vec3 soaked_moss = vec3(0.6, 0.85, 0.45);
		if (detail > 0.0) {
			cushion = mix(0.5, planar(moss_height, p, dx, dy, q.a, moss_scale, vec2(0.53, 0.19)).r, detail);
			vec3 tex = planar(moss_albedo, p, dx, dy, q.a, moss_scale, vec2(0.53, 0.19)).rgb * moss_tint * (0.8 + 0.4 * cushion);
			moss_color = mix(moss_color, tex, detail);
		}
		moss_color *= mix(vec3(1.0), soaked_moss, smoothstep(0.15, 0.5, spray));
		// On the benches, fallen needles and brown dead moss between the cushions.
		if (soil > 0.05) {
			vec3 needles = litter_tint * 0.18;
			if (detail > 0.0) {
				vec3 tex = planar(litter_albedo, p, dx, dy, 1, litter_scale, vec2(0.13, 0.41)).rgb;
				needles = mix(needles, mix(vec3(luminance(tex)), tex, 0.7) * litter_tint, detail);
			}
			moss_color = mix(moss_color, needles, soil * (1.0 - smoothstep(0.3, 0.6, cushion)) * 0.8);
		}
		moss = smoothstep(-0.06, 0.06, (moss_cover - 0.5) * 2.4 + (cushion * 0.55 - rock_height * 0.45));
		albedo = mix(albedo, moss_color, moss);
	}
	// The falls' heaviest spray: black-green slime on rock that is always running wet.
	float slimed = smoothstep(0.7, 0.95, spray) * (1.0 - moss);
	albedo = mix(albedo, slime * (0.7 + 0.6 * shade), slimed * 0.85);
	// Everything the spray reaches is soaked: dark.
	albedo *= mix(1.0, 0.6, smoothstep(0.1, 0.6, spray));

	// ---- wet ----------------------------------------------------------------------------------------------------------
	float wet = clamp(max(damp, running), 0.0, 1.0);
	albedo *= mix(1.0, 0.55, wet * (1.0 - moss * 0.4) * (1.0 - lichen * 0.3));
	roughness = mix(roughness, 0.85, lichen * 0.8);
	roughness *= mix(1.0, 0.82, damp * (1.0 - moss) * (1.0 - lichen * 0.6));
	// Water running in a film catches the sky: the streaks' cores and the spray shine.
	roughness = mix(roughness, 0.28, running * (1.0 - moss * 0.7));
	roughness = mix(roughness, 0.88, moss * (1.0 - running * 0.5));
	roughness = mix(roughness, 0.9, shelter * (1.0 - running));
	roughness = mix(roughness, 0.95, underside);
	normal = normalize(mix(normal, n, moss * 0.65));
	occlusion = mix(occlusion, 0.7 + 0.3 * rock_height, moss);
	// Under the water: dark weed.
	float weedy = 1.0 - smoothstep(-0.4, 0.05, p.y - sea_level);
	albedo = mix(albedo, slime * 1.4 + rock * 0.25, weedy);

#ifdef CLIFF_KIT
	albedo *= mix(1.0, cavity_albedo, cavity);
	occlusion *= mix(1.0, cavity_occlusion, cavity) * baked_occlusion;
#endif
	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness, 0.08, 1.0);
	SPECULAR = 0.4 * (1.0 - 0.6 * cavity) * (1.0 - 0.5 * joint_crack) * (1.0 - 0.6 * underside);
	// Out of the sky: an overhang's underside, the rock under its lip, the crevices.
	AO = occlusion * mix(1.0, 0.88, under) * mix(1.0, 0.7, shelter) * mix(1.0, 0.6, clamp(crevice, 0.0, 1.0) * (1.0 - moss * 0.5));
	AO_LIGHT_AFFECT = 0.3;
	if (on_map) {
		normal = normalize((MODEL_MATRIX * vec4(normal, 0.0)).xyz);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
}

#ifndef CLIFF_KIT
// The wall receives no shadow maps (render_mode shadows_disabled): Ultra's soft sun filter cost about 0.9 ms of the
// views facing it (DECISIONS 131). The sun stands behind the cliff in every light, so its face is in the cliff's own
// shadow; what of it could see the sun (a buttress's flank, a ledge) is told per vertex by the bake (fjord.gd's sun:
// the height field traced toward each light's sun), and the lamps light it unshadowed.
void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float seen = LIGHT_IS_DIRECTIONAL ? sun_seen : 1.0;
	if (ndl > 0.0 && seen > 0.0) {
		vec3 h = normalize(VIEW + LIGHT);
		float ndv = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
		float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float ldh = clamp(dot(LIGHT, h), 0.0, 1.0);
		float a = ROUGHNESS * ROUGHNESS;
		float a2 = a * a;
		float d = ndh * ndh * (a2 - 1.0) + 1.0;
		float distribution = a2 / (3.14159265 * d * d);
		float visibility = 0.5 / (ndl * sqrt(ndv * ndv * (1.0 - a2) + a2) + ndv * sqrt(ndl * ndl * (1.0 - a2) + a2));
		float fresnel = 0.02 + 0.98 * pow(1.0 - ldh, 5.0);
		vec3 light_in = LIGHT_COLOR * ATTENUATION * ndl * seen;
		DIFFUSE_LIGHT += light_in / 3.14159265;
		SPECULAR_LIGHT += light_in * distribution * visibility * fresnel * SPECULAR_AMOUNT;
	}
}
#endif
