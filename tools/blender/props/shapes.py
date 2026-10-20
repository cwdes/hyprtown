"""Shapes for the Nordic props, on top of the buildings' kit (tools/blender/nordic_kit.py): turned forms (lathe),
tubes along a path, lofted hulls, irregular stones, cushions, leaves and grass blades, and books whose faces point
into the paper atlas (atlas.py). Everything is written in Godot's space (metres, X right, Y up, -Z the front), as
the kit is, and placed by an optional matrix (nordic_kit.frame, Matrix.Translation, ...).
"""
from __future__ import annotations

import math
import random

import bmesh
from mathutils import Matrix, Vector

import atlas
from nordic_kit import Kit, frame, v3

ATLAS = "nordic_atlas"


class PropKit(Kit):
    """The buildings' kit, its bevels taking the material of the faces they round (bmesh's bevel otherwise gives
    every new face the part's first material: a sofa's cushions would be rounded in its feet's black steel)."""

    def _bevel(self, tmp, width: float, segments: int):
        if width <= 0.0015:
            return
        result = bmesh.ops.bevel(tmp, geom=list(tmp.edges) + list(tmp.verts), offset=width, offset_type="OFFSET",
                                 segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True, material=-1)
        for face in result["faces"]:
            face.smooth = True


def at(x, y, z, yaw=0.0) -> Matrix:
    """A placement: turned yaw radians about Y (counter-clockwise seen from above, as Godot), then moved."""
    return Matrix.Translation(v3(x, y, z)) @ Matrix.Rotation(yaw, 4, "Y")


def _tile(kit: Kit, material: str) -> tuple[float, str | None]:
    spec = kit.specs.get(material, {})
    return (spec.get("tile") or 1.0), spec.get("grain")


def _face(tmp, verts, slot, smooth, expected: Vector | None = None):
    try:
        face = tmp.faces.new(verts)
    except ValueError:
        return None
    face.material_index = slot
    face.smooth = smooth
    if expected is not None:
        face.normal_update()
        if face.normal.dot(expected) < 0:
            face.normal_flip()
    return face


def lathe(kit: Kit, part, profile, material, sides=16, matrix: Matrix | None = None, smooth=True, turn=0.0,
          crease=40.0):
    """A turned form: profile [(radius, y), ...] from bottom to top, revolved about Y. A point with radius 0 closes
    the form there (a fan). Normals point away from the axis side of the profile (out for a pot, a barrel). Where the
    profile turns by more than `crease` degrees the form has a sharp edge; flat (level) bands are shaded flat."""
    part = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(material)
    tile, grain = _tile(kit, material)
    angles = [turn + 2 * math.pi * k / sides for k in range(sides)]

    def ring(r, y):
        if r <= 1e-6:
            return [tmp.verts.new((0.0, y, 0.0))]
        return [tmp.verts.new((r * math.cos(a), y, r * math.sin(a))) for a in angles]

    def direction(i):
        (r0, y0), (r1, y1) = profile[i], profile[i + 1]
        length = math.hypot(r1 - r0, y1 - y0) or 1.0
        return ((r1 - r0) / length, (y1 - y0) / length)

    # Each segment's own start and end rings, shared with its neighbour only where the profile bends gently.
    starts, ends = [], []
    previous_end = None
    for i in range(len(profile) - 1):
        if previous_end is not None:
            d0, d1 = direction(i - 1), direction(i)
            bend = math.degrees(math.acos(max(-1.0, min(1.0, d0[0] * d1[0] + d0[1] * d1[1]))))
            start = previous_end if bend < crease else ring(*profile[i])
        else:
            start = ring(*profile[i])
        end = ring(*profile[i + 1])
        starts.append(start)
        ends.append(end)
        previous_end = end
    arc = [0.0]
    for (r0, y0), (r1, y1) in zip(profile, profile[1:]):
        arc.append(arc[-1] + math.hypot(r1 - r0, y1 - y0))
    mean_r = max(1e-3, sum(r for r, _ in profile) / len(profile))
    for i in range(len(profile) - 1):
        (r0, y0), (r1, y1) = profile[i], profile[i + 1]
        n_r, n_y = (y1 - y0), -(r1 - r0)
        level = abs(y1 - y0) < 1e-6
        a, b = starts[i], ends[i]
        for k in range(sides):
            j = (k + 1) % sides
            angle = angles[k] + math.pi / sides
            expected = Vector((math.cos(angle) * n_r, n_y, math.sin(angle) * n_r))
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                verts = (a[0], b[k], b[j])
            elif len(b) == 1:
                verts = (a[k], a[j], b[0])
            else:
                verts = (a[k], a[j], b[j], b[k])
            face = _face(tmp, verts, slot, smooth and not level, expected)
            if face is None:
                continue
            for loop in face.loops:
                co = loop.vert.co
                ang = math.atan2(co.z, co.x) - turn
                # Keep a face's seam continuous.
                if k == sides - 1 and ang < 0.5 * math.pi / sides:
                    ang += 2 * math.pi
                if ang < -1e-6:
                    ang += 2 * math.pi
                index = i if abs(co.y - y0) < abs(co.y - y1) else i + 1
                around, along = ang * mean_r / tile, arc[index] / tile
                loop[tmp_uv].uv = (along, around) if grain == "u" else (around, along)
    kit._merge(part, tmp, tmp_uv, matrix)


def _frames(points, closed):
    """Parallel-transported frames (tangent, normal, binormal) along a polyline."""
    count = len(points)
    tangents = []
    for i in range(count):
        if closed:
            t = points[(i + 1) % count] - points[i - 1]
        else:
            t = points[min(i + 1, count - 1)] - points[max(i - 1, 0)]
        tangents.append(t.normalized())
    hint = Vector((0, 1, 0)) if abs(tangents[0].y) < 0.9 else Vector((1, 0, 0))
    normal = tangents[0].cross(hint).normalized()
    frames = []
    for i, t in enumerate(tangents):
        if i:
            normal = (normal - t * normal.dot(t)).normalized()
        frames.append((t, normal, t.cross(normal).normalized()))
    return frames


def tube(kit: Kit, part, points, radius, material, sides=8, closed=False, caps=True, smooth=True,
         matrix: Matrix | None = None, radii=None):
    """A round section swept along points (Godot space); radii (one per point) tapers it."""
    part = kit.part(part)
    points = [Vector(p) for p in points]
    if len(points) < 2:
        return
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(material)
    tile, _grain = _tile(kit, material)
    frames = _frames(points, closed)
    rings = []
    for i, (p, (t, n, b)) in enumerate(zip(points, frames)):
        r = radii[i] if radii else radius
        rings.append([tmp.verts.new(p + (n * math.cos(2 * math.pi * k / sides) + b * math.sin(2 * math.pi * k / sides)) * r)
                      for k in range(sides)])
    along = [0.0]
    for p0, p1 in zip(points, points[1:]):
        along.append(along[-1] + (p1 - p0).length)
    pairs = list(zip(range(len(rings)), range(1, len(rings))))
    if closed:
        pairs.append((len(rings) - 1, 0))
    for i0, i1 in pairs:
        for k in range(sides):
            j = (k + 1) % sides
            centre = (points[i0] + points[i1]) / 2
            face = _face(tmp, (rings[i0][k], rings[i0][j], rings[i1][j], rings[i1][k]), slot, smooth)
            if face is None:
                continue
            face.normal_update()
            if face.normal.dot(face.calc_center_median() - centre) < 0:
                face.normal_flip()
            for loop in face.loops:
                index = rings[i0].index(loop.vert) if loop.vert in rings[i0] else rings[i1].index(loop.vert)
                ring = i0 if loop.vert in rings[i0] else i1
                u = (along[ring] if not (closed and i1 == 0 and ring == 0) else along[-1] + (points[-1] - points[0]).length)
                v = (index if not (k == sides - 1 and index == 0) else sides) * 2 * math.pi * radius / sides
                loop[tmp_uv].uv = (u / tile, v / tile)
    if caps and not closed:
        for ring, t in ((rings[0], -frames[0][0]), (rings[-1], frames[-1][0])):
            face = _face(tmp, ring, slot, False, t)
            if face:
                for loop in face.loops:
                    loop[tmp_uv].uv = (0.0, 0.0)
    kit._merge(part, tmp, tmp_uv, matrix)


def torus(kit: Kit, part, centre, major, minor, material, sides=8, segments=24, axis="y", matrix=None):
    """A ring (a hoop, a tyre): its circle round `axis` through centre."""
    c = Vector(centre)
    pts = []
    for k in range(segments):
        a = 2 * math.pi * k / segments
        if axis == "y":
            pts.append(c + Vector((math.cos(a) * major, 0, math.sin(a) * major)))
        elif axis == "x":
            pts.append(c + Vector((0, math.cos(a) * major, math.sin(a) * major)))
        else:
            pts.append(c + Vector((math.cos(a) * major, math.sin(a) * major, 0)))
    tube(kit, part, pts, minor, material, sides=sides, closed=True, matrix=matrix)


def loft(kit: Kit, part, rings, material, smooth=True, close_ends=True, matrix=None, floor_run="x", wall_run="h"):
    """Rings of points (each the same count, in order round the section) joined by quads; the faces' normals point
    away from each section's centre. UVs box-projected at the material's scale (the kit's own rule)."""
    part = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(material)
    made = [[tmp.verts.new(Vector(p)) for p in ring] for ring in rings]
    centres = [sum((Vector(p) for p in ring), Vector()) / len(ring) for ring in rings]
    for i in range(len(made) - 1):
        a, b = made[i], made[i + 1]
        centre = (centres[i] + centres[i + 1]) / 2
        for k in range(len(a)):
            j = (k + 1) % len(a)
            face = _face(tmp, (a[k], a[j], b[j], b[k]), slot, smooth)
            if face is None:
                continue
            face.normal_update()
            if face.normal.dot(face.calc_center_median() - centre) < 0:
                face.normal_flip()
    if close_ends:
        for ring, c, other in ((made[0], centres[0], centres[1]), (made[-1], centres[-1], centres[-2])):
            _face(tmp, ring, slot, False, (c - other))
    kit._uv(part, tmp, tmp_uv, floor_run, wall_run)
    kit._merge(part, tmp, tmp_uv, matrix)


def stone(kit: Kit, part, centre, size, material="nordic_granite", seed=0, detail=2, yaw=0.0, smooth=True, flat=0.25):
    """An irregular stone: a displaced icosphere `size` (x, y, z) across, its base flattened by `flat` of its height,
    standing on y = centre.y (its lowest point), turned yaw about Y."""
    part = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    bmesh.ops.create_icosphere(tmp, subdivisions=detail, radius=0.5)
    rng = random.Random(seed)
    phase = [rng.uniform(0, 10) for _ in range(6)]
    for vert in tmp.verts:
        p = vert.co
        bump = (0.14 * math.sin(p.x * 5.1 + phase[0]) * math.cos(p.z * 4.3 + phase[1])
                + 0.08 * math.sin(p.y * 7.7 + phase[2] + p.x * 3.0) + 0.05 * math.cos(p.z * 9.1 + phase[3]))
        vert.co = p * (1.0 + bump)
        vert.co.x *= size[0]
        vert.co.y *= size[1]
        vert.co.z *= size[2]
    low = min(v.co.y for v in tmp.verts)
    cut = low + size[1] * flat
    for vert in tmp.verts:
        if vert.co.y < cut:
            vert.co.y = cut + (vert.co.y - cut) * 0.15
    low = min(v.co.y for v in tmp.verts)
    for vert in tmp.verts:
        vert.co.y -= low
    slot = part.slot(material)
    for face in tmp.faces:
        face.material_index = slot
        face.smooth = smooth
    kit._uv(part, tmp, tmp_uv)
    kit._merge(part, tmp, tmp_uv, at(centre[0], centre[1], centre[2], yaw))


def cushion(kit: Kit, part, lo, hi, material, round_=0.045, matrix=None, segments=3):
    """A soft block: a box with generous rounded edges, smooth-shaded."""
    lo, hi = Vector(lo), Vector(hi)
    r = min(round_, 0.45 * min(hi - lo))
    kit.box(part, lo, hi, material, bevel=r, segments=segments, matrix=matrix)


def pillow(kit: Kit, part, lo, hi, material, round_=0.05, puff=(0.0, 0.0, 0.0), matrix=None, cuts=5):
    """An upholstered block, soft: a box from lo to hi with generously rounded edges and corners (radius round_), whose
    faces swell out in the middle (puff: how far the middle of the faces across x, y and z bulges past the box), as a
    stuffed cushion's do, smooth-shaded. A thin block with a large puff across its thin axis is a throw pillow: thick
    in the middle, thin at its seam. Its vertices crowd towards the edges so the rounds stay round."""
    part = kit.part(part)
    lo, hi = Vector(lo), Vector(hi)
    lo, hi = Vector([min(a, b) for a, b in zip(lo, hi)]), Vector([max(a, b) for a, b in zip(lo, hi)])
    centre = (lo + hi) / 2
    half = (hi - lo) / 2
    r = min(round_, 0.96 * min(half))
    inner = [half[k] - r for k in range(3)]
    tmp, tmp_uv = kit._scratch()
    bmesh.ops.create_cube(tmp, size=2.0)
    bmesh.ops.subdivide_edges(tmp, edges=list(tmp.edges), cuts=cuts, use_grid_fill=True)
    slot = part.slot(material)
    for vert in tmp.verts:
        c = [max(-1.0, min(1.0, a)) for a in vert.co]
        c = [math.copysign(0.4 * abs(a) + 0.6 * math.sin(abs(a) * math.pi / 2), a) for a in c]
        p = Vector((c[0] * half[0], c[1] * half[1], c[2] * half[2]))
        q = Vector([max(-inner[k], min(inner[k], p[k])) for k in range(3)])
        d = p - q
        if d.length > 1e-9:
            p = q + d.normalized() * r
        for a in range(3):
            if not puff[a]:
                continue
            b, e = [k for k in range(3) if k != a]
            p[a] += math.copysign(puff[a], c[a]) * (1 - c[b] ** 2) * (1 - c[e] ** 2) * abs(c[a]) ** 4
        vert.co = p + centre
    for face in tmp.faces:
        face.material_index = slot
        face.smooth = True
    kit._uv(part, tmp, tmp_uv)
    kit._merge(part, tmp, tmp_uv, matrix)


def leaf(kit: Kit, part, base, direction, up, length, width, material="nordic_leaf", fold=0.25):
    """A leaf: a pointed blade from base along direction, `up` the side its face looks to, folded a little along
    its midrib. Two-sided by its material."""
    part = kit.part(part)
    base, d, u = Vector(base), Vector(direction).normalized(), Vector(up).normalized()
    side = d.cross(u).normalized()
    u = side.cross(d).normalized()
    tmp, tmp_uv = kit._scratch()
    tip = base + d * length
    mid = base + d * length * 0.42
    left = mid + side * width * 0.5 - u * width * fold
    right = mid - side * width * 0.5 - u * width * fold
    vs = [tmp.verts.new(p) for p in (base, right, tip, left)]
    slot = part.slot(material)
    for tri in ((vs[0], vs[1], vs[2]), (vs[0], vs[2], vs[3])):
        face = _face(tmp, tri, slot, True, u)
        if face:
            for loop in face.loops:
                loop[tmp_uv].uv = (0.5, 0.5)
    kit._merge(part, tmp, tmp_uv)


def blade(kit: Kit, part, base, top, width, material="nordic_grass"):
    """A grass blade arching from base out to top: a tapering quad and a tip (two-sided by its material)."""
    part = kit.part(part)
    base, top = Vector(base), Vector(top)
    out = Vector((top.x - base.x, 0.0, top.z - base.z))
    mid = base + Vector((out.x * 0.3, (top.y - base.y) * 0.72, out.z * 0.3))
    d = (top - base).normalized()
    side = d.cross(Vector((0, 1, 0))) if abs(d.y) < 0.98 else Vector((1, 0, 0))
    side = side.normalized() if side.length > 1e-4 else Vector((1, 0, 0))
    tmp, tmp_uv = kit._scratch()
    vs = [tmp.verts.new(p) for p in (base - side * width / 2, base + side * width / 2,
                                      mid + side * width * 0.32, mid - side * width * 0.32, top)]
    slot = part.slot(material)
    for verts in ((vs[0], vs[1], vs[2], vs[3]), (vs[3], vs[2], vs[4])):
        face = _face(tmp, verts, slot, True)
        if face:
            for loop in face.loops:
                loop[tmp_uv].uv = (0.5, 0.5)
    kit._merge(part, tmp, tmp_uv)


def tuft(kit: Kit, part, base, rng: random.Random, height=0.35, blades=9, spread=0.12, width=0.012, material="nordic_grass"):
    """A clump of grass blades arching out from base."""
    base = Vector(base)
    for _ in range(blades):
        a = rng.uniform(0, 2 * math.pi)
        lean = rng.uniform(0.15, 0.6)
        h = height * rng.uniform(0.6, 1.1)
        root = base + Vector((math.cos(a), 0, math.sin(a))) * rng.uniform(0, spread * 0.3)
        top = root + Vector((math.cos(a) * lean * h, h, math.sin(a) * lean * h))
        blade(kit, part, root, top, width * rng.uniform(0.8, 1.3), material)


# ---- books --------------------------------------------------------------------------------------------------

def _quad_uv(tmp, tmp_uv, slot, corners, uvs, expected):
    vs = [tmp.verts.new(Vector(c)) for c in corners]
    face = _face(tmp, vs, slot, False)
    if face is None:
        return
    face.normal_update()
    flipped = face.normal.dot(expected) < 0
    if flipped:
        face.normal_flip()
    for loop in face.loops:
        loop[tmp_uv].uv = uvs[vs.index(loop.vert)]


def book(kit: Kit, part, size, spine: int, cover: int, pages="cream", matrix: Matrix | None = None, bottom=False):
    """A book standing on y = 0: `size` (thickness x, height y, depth z), its spine on the -Z face (facing the room),
    its front cover on -X, the head up. Faces point into the atlas: the spine's cell, the cover's, the page edges'."""
    part = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(ATLAS)
    t, h, d = size
    x0, x1, y0, y1, z0, z1 = -t / 2, t / 2, 0.0, h, 0.0, d
    su0, sv0, su1, sv1 = atlas.spine_rect(spine)
    cu0, cv0, cu1, cv1 = atlas.cover_rect(cover)
    pu0, pv0, pu1, pv1 = atlas.strip_rect("page_" + pages)
    # The spine (-Z), seen from the room: its right is -X; the head at the cell's top.
    _quad_uv(tmp, tmp_uv, slot, [(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)],
             [(su0, sv0), (su1, sv0), (su1, sv1), (su0, sv1)], Vector((0, 0, -1)))
    # The front cover (-X), the hinge (the spine's side) on its left.
    _quad_uv(tmp, tmp_uv, slot, [(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)],
             [(cu0, cv0), (cu1, cv0), (cu1, cv1), (cu0, cv1)], Vector((-1, 0, 0)))
    # The back cover (+X): the same cloth, mirrored.
    _quad_uv(tmp, tmp_uv, slot, [(x1, y0, z0), (x1, y0, z1), (x1, y1, z1), (x1, y1, z0)],
             [(cu0, cv0), (cu0 + (cu1 - cu0) * 0.08, cv0), (cu0 + (cu1 - cu0) * 0.08, cv1), (cu0, cv1)], Vector((1, 0, 0)))
    # The page edges: the top, the fore-edge (+Z) and, for a book lying down, the bottom; leaves run along u.
    _quad_uv(tmp, tmp_uv, slot, [(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)],
             [(pu0, pv0), (pu1, pv0), (pu1, pv1), (pu0, pv1)], Vector((0, 1, 0)))
    _quad_uv(tmp, tmp_uv, slot, [(x0, y0, z1), (x0, y1, z1), (x1, y1, z1), (x1, y0, z1)],
             [(pu0, pv0), (pu1, pv0), (pu1, pv1), (pu0, pv1)], Vector((0, 0, 1)))
    if bottom:
        _quad_uv(tmp, tmp_uv, slot, [(x0, y0, z0), (x0, y0, z1), (x1, y0, z1), (x1, y0, z0)],
                 [(pu0, pv0), (pu1, pv0), (pu1, pv1), (pu0, pv1)], Vector((0, -1, 0)))
    kit._merge(part, tmp, tmp_uv, matrix)


def books_row(kit: Kit, part, rng: random.Random, place: Matrix, length, clearance, depth, fill=0.88, lean=True) -> int:
    """Fills a shelf: books standing along place's +X from 0 to length on y = 0, spines at z = 0 facing -Z, up to
    depth deep, under clearance; runs of a set, a folio now and then, gaps, a short stack lying flat, and a book
    leaning at the end of a run. Returns how many books."""
    count, s = 0, rng.uniform(0.0, 0.04)
    while s < length - 0.03:
        if rng.random() > fill:
            s += rng.uniform(0.08, 0.25)
            continue
        if rng.random() < 0.07 and length - s > 0.32:
            w = rng.uniform(0.17, 0.25)
            y = 0.0
            for k in range(rng.randint(2, 4)):
                tk = rng.uniform(0.025, 0.045)
                spot = (place @ at(s + w / 2, y, 0.01 + w * 0.36, rng.uniform(-0.06, 0.06))
                        @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Translation((-tk / 2, -w / 2, -w * 0.36)))
                book(kit, part, (tk, w, w * 0.72), rng.randrange(atlas.SPINES), rng.randrange(atlas.COVERS),
                     rng.choice(atlas.PAGES[:3]), spot)
                y += tk
                count += 1
            s += w + rng.uniform(0.02, 0.05)
            continue
        run = 1 + int(rng.random() ** 2 * 8)
        tall = rng.uniform(0.66, 0.92)
        thick = rng.uniform(0.024, 0.05)
        deep = rng.uniform(0.15, depth)
        series = rng.randrange(atlas.SPINES)
        pages = rng.choice(atlas.PAGES)
        for k in range(run):
            if s >= length - 0.03:
                break
            w = thick * rng.uniform(0.92, 1.08)
            hgt = min(clearance - 0.02, clearance * tall * rng.uniform(0.98, 1.02))
            if rng.random() < 0.07:
                hgt = min(clearance - 0.015, clearance * rng.uniform(0.9, 0.97))
                w = rng.uniform(0.03, 0.06)
            spine = series if rng.random() < 0.55 else rng.randrange(atlas.SPINES)
            setback = rng.uniform(0.0, 0.02)
            book(kit, part, (w, hgt, deep), spine, rng.randrange(atlas.COVERS), pages,
                 place @ Matrix.Translation((s + w / 2, 0.0, setback)))
            s += w + rng.uniform(0.0, 0.003)
            count += 1
        if lean and rng.random() < 0.12 and length - s > 0.12:
            w = rng.uniform(0.025, 0.04)
            hgt = min(clearance - 0.03, clearance * rng.uniform(0.7, 0.85))
            angle = -rng.uniform(0.18, 0.32)
            spot = place @ Matrix.Translation((s + 0.01, 0.0, 0.01)) @ Matrix.Rotation(angle, 4, "Z") @ Matrix.Translation((w / 2, 0, 0))
            book(kit, part, (w, hgt, rng.uniform(0.16, depth)), rng.randrange(atlas.SPINES), rng.randrange(atlas.COVERS),
                 "cream", spot)
            s += w + hgt * math.sin(-angle) + 0.02
            count += 1
    return count


def book_stack(kit: Kit, part, rng: random.Random, place: Matrix, books=3, size=(0.24, 0.17)) -> float:
    """Books lying flat in a stack on y = 0 (the top one's front cover up), each a little turned. Returns its height."""
    y = 0.0
    for k in range(books):
        w = size[0] * rng.uniform(0.82, 1.08)
        dpt = size[1] * rng.uniform(0.85, 1.05)
        t = rng.uniform(0.022, 0.045)
        turn = rng.uniform(-0.12, 0.12)
        # Lay a standing book on its back cover: its -X (front cover) faces up.
        spot = place @ at(0.0, y, 0.0, turn) @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Translation((-t / 2, -w / 2, -dpt / 2))
        book(kit, part, (t, w, dpt), rng.randrange(atlas.SPINES), rng.randrange(atlas.COVERS), "cream", spot)
        y += t
    return y


def atlas_quad(kit: Kit, part, corners, cell: str, expected, repeat=(1, 1)):
    """A flat panel through corners (a, b, c, d) showing an atlas strip cell, `repeat` times across and up (as
    separate quads, so a periodic cell like the pegboard tiles)."""
    part = kit.part(part)
    a, b, c, d = (Vector(p) for p in corners)
    u0, v0, u1, v1 = atlas.strip_rect(cell)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(ATLAS)
    nu, nv = repeat
    for i in range(nu):
        for j in range(nv):
            def p(fu, fv):
                bottom = a.lerp(b, fu)
                top = d.lerp(c, fu)
                return bottom.lerp(top, fv)
            q = [p(i / nu, j / nv), p((i + 1) / nu, j / nv), p((i + 1) / nu, (j + 1) / nv), p(i / nu, (j + 1) / nv)]
            _quad_uv(tmp, tmp_uv, slot, q, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], Vector(expected))
    kit._merge(part, tmp, tmp_uv)
