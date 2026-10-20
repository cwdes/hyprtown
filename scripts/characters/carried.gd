extends RefCounted
## The book on the council's table (scripts/council_residents.gd): a plain mesh (no skeleton) with its materials
## attached, built once and shared; place it with a MeshInstance3D. Never mutate what comes back.
const Kit = preload("res://scripts/geometry.gd")
const Forge = preload("res://scripts/characters/forge.gd")

const GOLD := Color("d2a84c")

static var _cache := {}

static func clear() -> void:
	_cache.clear()

static func _cached(key: String, make: Callable) -> Variant:
	if not _cache.has(key):
		_cache[key] = make.call()
	return _cache[key]

static func _forge() -> Forge:
	var forge := Forge.new(null)
	forge.skinned = false
	return forge

## The Mailman's book, lying flat with its base on y = 0: dark leather boards over a cream page
## block, four raised bands on the spine, gold corners and a compass rose on the cover. 0.22 x 0.30 m.
static func book() -> Mesh:
	if _cache.has("book"):
		return _cache["book"]
	var f := _forge()
	var leather := fabric("brown_leather", Color("4a2f21"), 4.0, 0.75, 0.9)
	var gold := Kit.material(GOLD, 0.95, 0.26)
	var half := Vector2(0.11, 0.15)
	var rise := 0.006
	# Boards top and bottom, page block between, spine rolled round the left edge.
	f.use(leather)
	for y in [0.003, 0.049]:
		f.lathe(PackedVector2Array([Vector2(0, -1.0), Vector2(0.9, -1.0), Vector2(1.0, -0.5), Vector2(1.0, 0.5), Vector2(0.9, 1.0), Vector2(0, 1.0)]),
			Vector3.ZERO, 16, Forge.at(Vector3(0.004, y, 0), Basis.from_scale(Vector3(1, 0.0032, 1))), half.x, half.y, 4.5)
	f.tube(Vector3(-half.x, 0.026, -half.y), Vector3(-half.x, 0.026, half.y), 0.0275, 0.0275, 12, 1)
	f.use(Kit.material(Color("e8dcc0"), 0.0, 0.7))
	f.lathe(PackedVector2Array([Vector2(0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(0, 1.0)]),
		Vector3.ZERO, 12, Forge.at(Vector3(0.006, 0.026, 0), Basis.from_scale(Vector3(1, 0.021, 1))), half.x - 0.008, half.y - 0.008, 6.0)
	f.use(gold)
	for k in 4:
		f.torus(0.0265, 0.0025, Vector3.ZERO, 10, 3, Forge.at(Vector3(-half.x, 0.026, lerpf(-0.105, 0.105, float(k) / 3.0)), Basis(Vector3.RIGHT, PI / 2) * Basis(Vector3.UP, 0)), 1.0, 1.0)
	for corner in [Vector2(1, 1), Vector2(1, -1)]:
		f.lathe(PackedVector2Array([Vector2(0, -1.0), Vector2(0.9, -1.0), Vector2(1.0, 1.0), Vector2(0, 1.0)]), Vector3.ZERO, 8,
			Forge.at(Vector3(half.x - 0.012, 0.026, corner.y * (half.y - 0.012)), Basis.from_scale(Vector3(1, 0.029, 1))), 0.016, 0.016, 3.0)
	f.use(emblem(GOLD))
	var rows := []
	for i in 2:
		var ring := PackedVector3Array()
		for j in 2:
			ring.append(Vector3(0.006 + (float(1 - i) - 0.5) * 0.11, 0.0525, (float(j) - 0.5) * 0.11))
		rows.append(ring)
	f.grid(rows, false, Transform3D.IDENTITY, true, false, Forge.UV.UNIT)
	_cache["book"] = f.commit(AABB(Vector3(-0.15, -0.02, -0.2), Vector3(0.3, 0.1, 0.4)))
	return _cache["book"]

# ---- what it is made of -----------------------------------------------------------------------------------------

## The average colour of a texture in linear light, cached: the photographs have colour casts of their
## own (Poly Haven's linen is blue, its velvet crimson), and a garment's `tint` is what it should look
## like on average, so the cast is divided out.
static func _mean_linear(texture_name: String, texture: Texture2D) -> Color:
	return _cached("mean|" + texture_name, func() -> Color:
		var image: Image = texture.get_image() if texture != null else null
		if image == null or image.is_empty():
			return Color(1, 1, 1, 1)
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		image.srgb_to_linear()
		image.resize(1, 1, Image.INTERPOLATE_LANCZOS)
		return image.get_pixel(0, 0))

## Rim light is off by default: Godot adds it from every light whatever the surface faces, so a low sun
## behind a character turns a rim into a beige wash over its dark cloth.
## A photographed cloth (assets/manifest.json), UV-mapped at `tiles` repeats per metre. `tint` is the
## cloth's average colour. Double sided: robes and cloaks are single sheets. Falls back to a plain colour
## when the texture is missing.
static func fabric(texture: String, tint: Color, tiles: float = 3.0, roughness: float = 0.92, normal: float = 0.8, rim: float = 0.0, vertex_colors: bool = false) -> Material:
	var key := "fabric|%s|%s|%.2f|%.2f|%.2f|%.2f|%s" % [texture, str(tint), tiles, roughness, normal, rim, vertex_colors]
	return _cached(key, func() -> Material:
		var folder := "res://assets/external/polyhaven/textures/%s/%s_%%s_%s.jpg" % [texture, texture, Kit.texture_resolution(texture)]
		var result: BaseMaterial3D
		if ResourceLoader.exists(folder % "diff"):
			var orm := ORMMaterial3D.new()
			orm.albedo_texture = load(folder % "diff")
			orm.normal_enabled = true
			orm.normal_texture = load(folder % "nor_gl")
			orm.normal_scale = normal
			orm.orm_texture = load(folder % "arm")
			result = orm
		else:
			push_warning("Missing texture %s: run `python3 tools/fetch_assets.py`." % texture)
			result = StandardMaterial3D.new()
		if result is ORMMaterial3D:
			var mean := _mean_linear(texture, result.albedo_texture)
			var wanted := tint.srgb_to_linear()
			var ratio := Color(minf(wanted.r / maxf(mean.r, 0.03), 12.0), minf(wanted.g / maxf(mean.g, 0.03), 12.0), minf(wanted.b / maxf(mean.b, 0.03), 12.0), tint.a)
			result.albedo_color = ratio.linear_to_srgb()
		else:
			result.albedo_color = tint
		result.roughness = roughness
		result.uv1_scale = Vector3(tiles, tiles, 1.0)
		result.cull_mode = BaseMaterial3D.CULL_DISABLED
		if rim > 0.0:
			result.rim_enabled = true
			result.rim = rim
			result.rim_tint = 0.6
		result.vertex_color_use_as_albedo = vertex_colors
		return result)

const EMBLEM_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 ink : source_color = vec4(0.83, 0.64, 0.25, 1.0);
uniform vec4 field : source_color = vec4(0.0, 0.0, 0.0, 0.0);
uniform float metallic_amount = 0.8;
uniform float rough = 0.34;

// A compass rose on UV 0..1: two rings, tick marks between them, a star of four long and four short
// points, a hollow heart with a dot. Drawn with smooth edges, then cut by alpha scissor.
float edge(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float aa = max(fwidth(r), 0.002) * 1.4;
	float m = 0.0;
	m = max(m, edge(abs(r - 0.94) - 0.028, aa));
	m = max(m, edge(abs(r - 0.80) - 0.014, aa));
	m = max(m, edge(abs(r - 0.42) - 0.012, aa));
	float tick = abs(fract(a * 48.0 / 6.2831853) - 0.5) * 2.0;
	m = max(m, edge(tick - 0.34, aa * 8.0) * edge(abs(r - 0.87) - 0.045, aa));
	float long_points = pow(abs(cos(2.0 * a)), 10.0);
	float short_points = pow(abs(cos(2.0 * (a - 0.7853982))), 10.0);
	float reach = 0.10 + 0.66 * long_points + 0.40 * short_points;
	float star = edge(r - reach, aa);
	float heart = smoothstep(0.075 - aa, 0.075 + aa, r);
	float dot_ = edge(r - 0.03, aa);
	m = max(m, star * heart);
	m = max(m, dot_);
	float ground = field.a * edge(r - 0.98, aa);
	vec3 colour = mix(field.rgb, ink.rgb, m);
	ALBEDO = colour;
	METALLIC = mix(0.0, metallic_amount, m);
	ROUGHNESS = mix(0.8, rough, m);
	ALPHA = max(m, ground);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
"""

## A compass rose as a decal: `field` is the disc behind it (alpha 0 for none).
static func emblem(ink: Color = GOLD, field: Color = Color(0, 0, 0, 0)) -> Material:
	return _cached("emblem|%s|%s" % [str(ink), str(field)], func() -> Material:
		var shader := Shader.new()
		shader.code = EMBLEM_SHADER
		var result := ShaderMaterial.new()
		result.shader = shader
		result.set_shader_parameter("ink", ink)
		result.set_shader_parameter("field", field)
		return result)
