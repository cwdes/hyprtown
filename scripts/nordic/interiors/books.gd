extends RefCounted
## Books on shelves, merged into one surface ("books" in interior_kit.gd). They draw from the book atlas (assets/nordic/props/textures/books.jpg, painted by tools/blender/
## props/books_atlas.py): 256 spines in the styles of real editions (a black paperback with a coloured band, green or red
## cloth for the Greek and Latin classics, gilt-ruled cloth, pale paperbacks, worn calf with raised bands, modern
## paperbacks, dust jackets, Bibles), the first `titled` of them lettered with real titles in serif for the hero shelves.
## A shelf is runs of a set in one binding (each book a different spine of the same family, never the same twice in a
## row nor within the last few), thick and thin, tall and short, the odd folio, gaps, a book leaning on a run, bookends,
## short stacks lying at a slant, every spine set back a little differently so the light finds depth between them.
## Every spine is a real book (DECISIONS 147, grown 2026-10-10), each work in one to three editions; a bookcase shows a
## work once (`begin_case()` starts one; past SEEN_MAX works shown it starts over by itself), so no title repeats
## along a shelf or a bay.
##
##   Books.row(m, frame, length, clearance, depth, rng)   # a shelf's books along frame's +X, spines facing its -Z

const KEY := "books"
const IMAGE := "res://assets/nordic/props/textures/books.jpg"
const CELLS := "res://assets/nordic/props/textures/books.json"

static var _data := {}
## The works (books.json's "works") shown since begin_case(), so a bookcase never shows one book twice.
static var _seen := {}
const SEEN_MAX := 100

static func _uv(cell: Array, size: Array, inset: float) -> Rect2:
	return Rect2((float(cell[0]) + inset) / float(size[0]), (float(cell[1]) + inset) / float(size[1]),
		(float(cell[2]) - 2.0 * inset) / float(size[0]), (float(cell[3]) - 2.0 * inset) / float(size[1]))

## The atlas's cells as UV rectangles, its spine metadata, and the spines grouped by family (titled or generic).
static func data() -> Dictionary:
	if not _data.is_empty():
		return _data
	var found: Dictionary = {"spines": [], "covers": [], "meta": [], "titled": 0, "groups": {}, "pages": []}
	if FileAccess.file_exists(CELLS):
		var raw = JSON.parse_string(FileAccess.get_file_as_string(CELLS))
		if raw is Dictionary:
			var size: Array = raw["size"]
			for cell: Array in raw["spines"]:
				found["spines"].append(_uv(cell, size, 1.0))
			for cell: Array in raw["covers"]:
				found["covers"].append(_uv(cell, size, 1.5))
			for key: String in raw:
				if key.begins_with("page_") or key.begins_with("bookend_"):
					found[key] = _uv(raw[key], size, 1.5)
			found["meta"] = raw["meta"]
			found["titled"] = int(raw["titled"])
			found["pages"] = raw["page_kinds"]
			found["works"] = raw.get("works", [])
			var groups: Dictionary = found["groups"]
			for n in (raw["meta"] as Array).size():
				var group := "%d%s" % [int(raw["meta"][n][0]), "t" if n < found["titled"] else "g"]
				if not groups.has(group):
					groups[group] = []
				groups[group].append(n)
	_data = found
	return _data

static func clear_caches() -> void:
	_data.clear()
	_seen.clear()

## Starts a bookcase: the works it shows are counted afresh.
static func begin_case() -> void:
	_seen.clear()

## The work a spine is an edition of (its index in books.json's "works"), or the spine itself in an older atlas.
static func work(spine: int) -> int:
	var works: Array = data().get("works", [])
	return int(works[spine]) if spine < works.size() else spine

## Whether the bookcase can still take this spine: not one of `recent`, and its work not shown yet.
static func _fresh(spine: int, recent: Array) -> bool:
	return not recent.has(spine) and not _seen.has(work(spine))

static func _shown(spine: int) -> void:
	if _seen.size() >= SEEN_MAX:
		_seen.clear()
	_seen[work(spine)] = true

## The shared material: the book atlas, each face tinted by its vertex colour.
static func material() -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.resource_name = "nordic_books"
	if ResourceLoader.exists(IMAGE):
		made.albedo_texture = load(IMAGE)
	else:
		made.albedo_color = Color("6b5d50")
	made.vertex_color_use_as_albedo = true
	made.vertex_color_is_srgb = true
	made.roughness = 0.78
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return made

static func _cell(list: String, index: int) -> Rect2:
	var found: Array = data()[list]
	return found[index % found.size()] if not found.is_empty() else Rect2(0, 0, 1, 1)

static func _strip(label: String) -> Rect2:
	return data().get(label, Rect2(0, 0, 1, 1))

static func spines() -> int:
	return maxi(1, (data()["spines"] as Array).size())

## How many of the atlas's first spines carry a real title (books.json's "titled"), for the hero shelves.
static func titled() -> int:
	return int(data()["titled"])

## [family, thickness x, height x, page edge name] of a spine.
static func meta(spine: int) -> Array:
	var all: Array = data()["meta"]
	if all.is_empty():
		return [0, 1.0, 1.0, "cream"]
	var m: Array = all[spine % all.size()]
	return [int(m[0]), float(m[1]), float(m[2]), (data()["pages"] as Array)[int(m[3])]]

## A spine for a shelf: from the titled ones for a hero shelf (one in ten generic), else from the generic ones.
static func pick(rng: RandomNumberGenerator, total: int, hero: bool) -> int:
	var named := mini(titled(), total)
	if named <= 0 or named >= total:
		return rng.randi() % total
	if hero and rng.randf() < 0.9:
		return rng.randi() % named
	return named + rng.randi() % (total - named)

## Another spine of `family` (a set in one binding), not one of `recent`.
static func _of_family(rng: RandomNumberGenerator, family: int, hero: bool, recent: Array, total: int) -> int:
	var groups: Dictionary = data()["groups"]
	var group := "%d%s" % [family, "t" if (hero and rng.randf() < 0.9) else "g"]
	if not groups.has(group):
		group = "%d%s" % [family, "g" if group.ends_with("t") else "t"]
	var pool: Array = groups.get(group, [])
	for attempt in 16:
		var n: int = pool[rng.randi() % pool.size()] if not pool.is_empty() else pick(rng, total, hero)
		if _fresh(n, recent):
			return n
	return _any(rng, total, hero, recent)

## Any spine the bookcase can still take (after a few tries, any not in `recent`).
static func _any(rng: RandomNumberGenerator, total: int, hero: bool, recent: Array) -> int:
	var n := pick(rng, total, hero)
	for attempt in 40:
		if _fresh(n, recent):
			return n
		n = pick(rng, total, hero)
	while recent.has(n):
		n = pick(rng, total, hero)
	return n

## A book standing on y = 0 in frame: x from x0 to x0 + w, up to h, its spine at z = z0 facing -Z, `deep` deep.
static func standing(m: RefCounted, frame: Transform3D, x0: float, w: float, h: float, z0: float, deep: float, spine: int, cover: int, pages: String, tint: Color) -> void:
	var x1 := x0 + w
	m.face_uv(KEY, Vector3(x1, 0, z0), Vector3(-w, 0, 0), Vector3(0, h, 0), _cell("spines", spine), frame, tint)
	m.face_uv(KEY, Vector3(x0, h, z0), Vector3(0, 0, deep), Vector3(w, 0, 0), _strip("page_" + pages), frame, tint)
	var front := _cell("covers", cover)
	m.face_uv(KEY, Vector3(x0, 0, z0), Vector3(0, 0, deep), Vector3(0, h, 0), front, frame, tint)
	var cloth := Rect2(front.position, Vector2(front.size.x * 0.08, front.size.y))
	m.face_uv(KEY, Vector3(x1, 0, z0 + deep), Vector3(0, 0, -deep), Vector3(0, h, 0), cloth, frame, tint)

## A book lying on y = y0 in frame: its length along x from x0 to x0 + l, t thick, its spine at z = z0 facing -Z.
static func lying(m: RefCounted, frame: Transform3D, x0: float, l: float, y0: float, t: float, z0: float, deep: float, spine: int, cover: int, tint: Color) -> void:
	var x1 := x0 + l
	m.face_uv(KEY, Vector3(x1, y0, z0), Vector3(-l, 0, 0), Vector3(0, t, 0), _cell("spines", spine), frame, tint, 1)
	m.face_uv(KEY, Vector3(x0, y0 + t, z0), Vector3(0, 0, deep), Vector3(l, 0, 0), _cell("covers", cover), frame, tint)
	var pages := _strip("page_cream")
	m.face_uv(KEY, Vector3(x1, y0, z0), Vector3(0, 0, deep), Vector3(0, t, 0), pages, frame, tint, 1)
	m.face_uv(KEY, Vector3(x0, y0, z0 + deep), Vector3(0, 0, -deep), Vector3(0, t, 0), pages, frame, tint, 1)

## A short stack of `count` books lying on a table or a shelf at frame's origin, the biggest at the bottom, each turned
## a little, every one a real book from the atlas (its spine towards frame's -Z), none shown already in this bookcase.
## Returns the stack's height.
static func stack(m: RefCounted, frame: Transform3D, count: int, rng: RandomNumberGenerator, length := 0.24, depth := 0.17) -> float:
	var y := 0.0
	var recent: Array = []
	var total := spines()
	for k in count:
		var spine := _any(rng, total, true, recent)
		_shown(spine)
		recent.append(spine)
		var info := meta(spine)
		var shrink := 1.0 - 0.07 * k * rng.randf_range(0.6, 1.2)
		var l := length * shrink * float(info[2])
		var d := depth * shrink
		var t := rng.randf_range(0.022, 0.04) * float(info[1])
		var turned := frame * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.12, 0.12)), Vector3(rng.randf_range(-0.01, 0.01), y, 0.0))
		lying(m, turned, -l * 0.5, l, 0.0, t, -d * 0.5, d, spine, rng.randi() % 16, shade(rng))
		y += t
	return y

## A book lying open on y = 0 at `at` in frame, its spine along +Z, a half `w` wide either side of it, `h` tall
## (the spine's length), its leaves `t` thick on a board: the open pages (the atlas's cream leaves, lit from above as
## a page block is), the fore-edges, the head and tail, the cover's cloth round the board.
static func open(m: RefCounted, frame: Transform3D, at: Vector3, w: float, h: float, t: float, cover: int, tint: Color) -> void:
	var pages := _strip("page_cream")
	var front := _cell("covers", cover)
	var cloth := Rect2(front.position, Vector2(front.size.x * 0.08, front.size.y))
	var b := 0.004
	var e := 0.006
	var o := at + Vector3(0, b, 0)
	m.face_uv(KEY, o + Vector3(-w, t, -h * 0.5), Vector3(0, 0, h), Vector3(w, 0, 0), pages, frame, tint, 1)
	m.face_uv(KEY, o + Vector3(0, t, -h * 0.5), Vector3(0, 0, h), Vector3(w, 0, 0), pages, frame, tint, 1)
	m.face_uv(KEY, o + Vector3(-w, 0, -h * 0.5), Vector3(0, 0, h), Vector3(0, t, 0), pages, frame, tint, 1)
	m.face_uv(KEY, o + Vector3(w, 0, h * 0.5), Vector3(0, 0, -h), Vector3(0, t, 0), pages, frame, tint, 1)
	m.face_uv(KEY, o + Vector3(-w, 0, h * 0.5), Vector3(2 * w, 0, 0), Vector3(0, t, 0), pages, frame, tint, 1)
	m.face_uv(KEY, o + Vector3(w, 0, -h * 0.5), Vector3(-2 * w, 0, 0), Vector3(0, t, 0), pages, frame, tint, 1)
	var c := at
	m.face_uv(KEY, c + Vector3(-w - e, 0, -h * 0.5 - e), Vector3(0, 0, h + 2 * e), Vector3(0, b, 0), cloth, frame, tint)
	m.face_uv(KEY, c + Vector3(w + e, 0, h * 0.5 + e), Vector3(0, 0, -h - 2 * e), Vector3(0, b, 0), cloth, frame, tint)
	m.face_uv(KEY, c + Vector3(-w - e, 0, h * 0.5 + e), Vector3(2 * w + 2 * e, 0, 0), Vector3(0, b, 0), cloth, frame, tint)
	m.face_uv(KEY, c + Vector3(w + e, 0, -h * 0.5 - e), Vector3(-2 * w - 2 * e, 0, 0), Vector3(0, b, 0), cloth, frame, tint)
	m.face_uv(KEY, c + Vector3(-w - e, b, -h * 0.5 - e), Vector3(0, 0, h + 2 * e), Vector3(2 * w + 2 * e, 0, 0), front, frame, tint)

static func shade(rng: RandomNumberGenerator) -> Color:
	var v := rng.randf_range(0.86, 1.04)
	return Color(v, v, v * rng.randf_range(0.97, 1.0))

## A bookend: a plate on y = 0 at x, `side` -1 (the books are to its left) or +1, `h` tall, with a short foot.
static func bookend(m: RefCounted, frame: Transform3D, x: float, side: float, h: float, deep: float, kind: int) -> void:
	var cell := _strip(["bookend_brass", "bookend_stone", "bookend_iron"][kind % 3])
	var t := 0.008
	var x0 := x if side > 0.0 else x - t
	var x1 := x0 + t
	var z0 := 0.012
	m.face_uv(KEY, Vector3(x1, 0, z0), Vector3(-t, 0, 0), Vector3(0, h, 0), cell, frame, Color.WHITE)
	m.face_uv(KEY, Vector3(x0, h, z0), Vector3(0, 0, deep), Vector3(t, 0, 0), cell, frame, Color.WHITE)
	m.face_uv(KEY, Vector3(x0, 0, z0), Vector3(0, 0, deep), Vector3(0, h, 0), cell, frame, Color.WHITE)
	m.face_uv(KEY, Vector3(x1, 0, z0 + deep), Vector3(0, 0, -deep), Vector3(0, h, 0), cell, frame, Color.WHITE)
	var f0 := x1 if side > 0.0 else x0 - 0.07
	m.face_uv(KEY, Vector3(f0 + 0.07, 0, z0), Vector3(-0.07, 0, 0), Vector3(0, 0.004, 0), cell, frame, Color.WHITE)
	m.face_uv(KEY, Vector3(f0, 0.004, z0), Vector3(0, 0, deep), Vector3(0.07, 0, 0), cell, frame, Color.WHITE)

## Fills one shelf: from frame's origin along its +X for `length`, books standing on y = 0 with their spines at
## z = 0 (facing -Z, into the room) and up to `depth` deep, under `clearance`. `fill` is how much of the shelf holds
## books. Returns how many books.
static func row(m: RefCounted, frame: Transform3D, length: float, clearance: float, depth: float, rng: RandomNumberGenerator, fill := 0.9, hero := false) -> int:
	var count := 0
	var total := spines()
	var recent: Array = []
	var s := rng.randf_range(0.0, 0.04)
	while s < length - 0.03:
		if rng.randf() > fill:
			s += rng.randf_range(0.08, 0.3)   # a gap
			continue
		if rng.randf() < 0.08 and length - s > 0.3:
			# A short stack lying flat, each book at a slight slant, a different spine each.
			var l0 := rng.randf_range(0.16, 0.27)
			var y := 0.0
			var cx := s + l0 * 0.5 + 0.02
			for k in rng.randi_range(2, 5):
				var t := rng.randf_range(0.02, 0.05)
				if y + t > clearance - 0.04:
					break
				var l := l0 * rng.randf_range(0.8, 1.05)
				var dp := minf(depth, l * rng.randf_range(0.65, 0.8))
				var spine := _any(rng, total, hero, recent)
				_shown(spine)
				recent.append(spine)
				var stack := frame * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.14, 0.14)), Vector3(cx + rng.randf_range(-0.012, 0.012), y, dp * 0.5 + 0.01))
				lying(m, stack, -l * 0.5, l, 0.0, t, -dp * 0.5, dp, spine, rng.randi() % 16, shade(rng))
				y += t
				count += 1
			recent = recent.slice(-5)
			s += l0 + rng.randf_range(0.05, 0.09)
			continue
		var run := 1 + int(pow(rng.randf(), 2.0) * (5.0 if hero else 9.0))
		var anchor := _any(rng, total, hero, recent)
		var family: int = meta(anchor)[0]
		var tall := rng.randf_range(0.66, 0.92)
		var thick := rng.randf_range(0.024, 0.042)
		var deep := rng.randf_range(0.16, depth)
		var tint := shade(rng)
		var last_h := 0.0
		var last_w := 0.0
		var last_spine := anchor
		for k in run:
			if s >= length - 0.03:
				break
			var spine := anchor if k == 0 else (_of_family(rng, family, hero, recent, total) if rng.randf() < 0.75 else _of_family(rng, int(meta(pick(rng, total, hero))[0]), hero, recent, total))
			if not _fresh(spine, recent):
				spine = _any(rng, total, hero, recent)
			_shown(spine)
			recent.append(spine)
			if recent.size() > 5:
				recent.pop_front()
			var info := meta(spine)
			var w: float = thick * float(info[1]) * rng.randf_range(0.9, 1.1)
			var h := minf(clearance - 0.02, clearance * tall * float(info[2]) * rng.randf_range(0.98, 1.03))
			if rng.randf() < 0.07:
				h = minf(clearance - 0.015, clearance * rng.randf_range(0.9, 0.98))   # a folio
				w = rng.randf_range(0.03, 0.06)
			var setback := rng.randf_range(0.0, 0.025)
			standing(m, frame, s, w, h, setback, deep, spine, rng.randi() % 16, info[3], tint * rng.randf_range(0.95, 1.04))
			s += w + rng.randf_range(0.0, 0.004)
			last_h = h
			last_w = w
			last_spine = spine
			count += 1
		# What ends a run: a bookend, a book leaning on it, or nothing.
		var after := rng.randf()
		if after < 0.2 and s < length - 0.2:
			var bh := clearance * rng.randf_range(0.5, 0.75)
			bookend(m, frame, s + 0.004, 1.0, bh, minf(deep, 0.12), rng.randi())
			s += 0.016
			if rng.randf() < 0.45 and fill < 1.0:
				s += rng.randf_range(0.1, 0.3)
		elif after < 0.4 and s < length - 0.25 and last_h > 0.0:
			var angle := rng.randf_range(0.12, 0.3)
			var spine := _of_family(rng, int(meta(last_spine)[0]), hero, recent, total)
			var info := meta(spine)
			var h := minf(clearance - 0.04, last_h * rng.randf_range(0.92, 1.0))
			var w: float = maxf(0.02, last_w * rng.randf_range(0.8, 1.15))
			var pivot := s + h * sin(angle) + 0.002
			var lean := frame * Transform3D(Basis(Vector3(0, 0, 1), angle), Vector3(pivot, 0, 0))
			standing(m, lean, 0.0, w, h, 0.0, deep, spine, rng.randi() % 16, info[3], tint)
			_shown(spine)
			recent.append(spine)
			s = pivot + w * cos(angle) + 0.004
			count += 1
			s += rng.randf_range(0.05, 0.2) if rng.randf() < 0.5 else 0.0
	return count
