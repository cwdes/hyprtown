"""The ground plants: heather, crowberry, fern, the grasses (a tussock, wavy hair-grass, a sedge), the herbs (fireweed,
yarrow), the dwarf shrubs (bilberry, lingonberry, dwarf birch), a moss cushion, juniper and a few cobbles, at two
levels of detail (LOD0 near, LOD1 a handful of cards). Cards are cut from the plants atlas (herbs.py: rendered from
modelled plants, cells 512 x 1024, so a card is twice as tall as it is wide). Godot's axes, the plant's base at the
origin. A clump's cards share its round normal (a tussock or a bush shades as one lit-on-top mass) and its inside and
foot are dark with the occlusion its own foliage casts (`occlude`), so it has volume and inner shadow.
"""
from __future__ import annotations

import math
import random

from mathutils import Vector

from geom import UP, Density, Geo, smoothstep
from trees import Tree, horizontal, rotate


def plant_occlusion(height: float, spread: float):
    """Darker low down and in the middle of the clump: about a third of the light at its foot, where it meets the
    ground (the contact shadow), all of it at its top."""
    import numpy as np

    def occ(pts):
        h = np.clip(pts[:, 1] / max(height, 0.05), 0.0, 1.0)
        r = np.clip(np.sqrt(pts[:, 0] ** 2 + pts[:, 2] ** 2) / max(spread, 0.05), 0.0, 1.0)
        return np.clip(0.5 + 0.44 * h ** 0.6 + 0.1 * r, 0.0, 1.0)
    return occ


def occlude(geo: Geo, levels: list, cell: float = 0.08, sigma: float = 1.0, floor: float = 0.3, share: float = 0.35):
    """The occlusion a plant's own foliage casts (geom.Density, as the trees' crowns have it, at a plant's scale):
    marched up and out through LOD0's cards from every corner, so a bush's inside and underside are dark and its
    outer, upper sprays lit. Multiplied into every level's corners."""
    lo, hi = geo.bounds()
    density = Density(lo, hi, cell)
    import numpy as np
    density.lo = np.array([lo.x - cell * 2, lo.y - cell * 2, lo.z - cell * 2], np.float32)
    size = np.array([hi.x - lo.x, hi.y - lo.y, hi.z - lo.z], np.float32) + cell * 4
    density.shape = tuple(int(v) for v in np.ceil(size / cell).astype(int) + 1)
    density.grid = np.zeros(density.shape, np.float32)
    part = geo.parts.get("foliage")
    if part is None:
        return
    for i in range(0, len(part.positions) - 2, 3):
        tri = part.positions[i:i + 3]
        centre = sum(tri, Vector()) / 3.0
        area = (tri[1] - tri[0]).cross(tri[2] - tri[0]).length * 0.5
        density.add(centre, area * share)
    reach = max(hi.y - lo.y, hi.x - lo.x, hi.z - lo.z) * 1.2
    for g in levels:
        g.shade(lambda pts: density.occlusion(pts, sigma=sigma, reach=reach, floor=floor))


def upright_cards(geo: Geo, rng, cells, count, radius, height, lean, aspect=0.5, wind=(0.0, 1.0), bend=0.0,
                  out_bias=1.0, centre=None, base_y=-0.04, sphere=None):
    """`count` cards standing up from within `radius` of `centre` (the origin), leaning out by `lean` (radians, min
    max), each `height` (min max) tall and `aspect` as wide, picked from `cells`, their bases at `base_y`; `sphere`
    (centre, radius, weight): the clump's round normal, which the cards share (geom.Geo.card)."""
    centre = centre or Vector((0.0, 0.0, 0.0))
    for k in range(count):
        a = k * 2.39996 + rng.uniform(-0.4, 0.4)
        r = radius * math.sqrt(rng.uniform(0.0, 1.0))
        base = centre + Vector((math.cos(a) * r, base_y, math.sin(a) * r))
        # Lean away from the plant's own middle, so lobes off to one side still open outward.
        spot = Vector((base.x, 0.0, base.z))
        out = spot.normalized() if spot.length > 0.05 else Vector((math.cos(a), 0, math.sin(a)))
        tilt = rng.uniform(*lean)
        axis = (UP * math.cos(tilt) + out * math.sin(tilt) * out_bias).normalized()
        # Face roughly across the outward direction, turned at random.
        side = rotate(out.cross(UP).normalized(), axis, rng.uniform(-0.9, 0.9))
        side = (side - axis * side.dot(axis)).normalized()
        h = rng.uniform(*height)
        normal_out = (out * 0.7 + UP * 0.7).normalized()
        geo.card("foliage", rng.choice(cells), base, axis, side, h, h * aspect, rng.random(), wind, normal_out,
                 bend=h * bend * rng.uniform(0.5, 1.0), sphere=sphere)


def mat_cards(geo: Geo, rng, cell, count, radius, size, height, centre=None, sphere=None, wind=(0.0, 0.25)):
    """`count` cards lying almost flat over a mat, showing `cell` (a mat drawn from above, herbs.render_mats), each
    `size` (min max) metres square, turned at random, their middles within `radius` of `centre` at `height` (min max),
    tilted a little out over the mat's dome; so from a few paces off a crowberry or lingonberry mat reads as the low
    carpet it is, not as sprays stood on end (DECISIONS 133)."""
    centre = centre or Vector((0.0, 0.0, 0.0))
    for k in range(count):
        a = k * 2.39996 + rng.uniform(-0.5, 0.5)
        r = radius * math.sqrt(rng.uniform(0.0, 1.0))
        mid = centre + Vector((math.cos(a) * r, rng.uniform(*height), math.sin(a) * r))
        s = rng.uniform(*size)
        turn = rng.uniform(0.0, math.tau)
        out = Vector((math.cos(a), 0.0, math.sin(a)))
        lift = (UP + out * (r / max(radius, 1e-3)) * 0.12).normalized()
        axis = Vector((math.cos(turn), 0.0, math.sin(turn)))
        axis = (axis - lift * axis.dot(lift)).normalized()
        side = lift.cross(axis).normalized()
        geo.card("foliage", cell, mid - axis * (s * 0.5), axis, side, s, s, rng.random(), wind, lift, sphere=sphere)


def dome_sprigs(geo: Geo, rng, cells, count, radius, height, length, wind=(0.0, 0.6), base_y=-0.03, normal=0.65,
                weights=None):
    """`count` short sprig cards standing out of a low dome `radius` across and `height` tall, each rooted a little
    inside the dome and pointing out along its normal, so together they make a rounded cushion (research 5.4: a
    heather plant reads as a dense olive-bronze cushion, not stalks). Their normals take `normal` of the dome's own,
    so the cushion shades as one mass, lit on top."""
    centre = Vector((0.0, base_y - height * 0.6, 0.0))
    for k in range(count):
        # Even over the dome by the golden angle, denser toward the rim's middle band.
        u = (k + 0.5) / count
        a = k * 2.39996 + rng.uniform(-0.3, 0.3)
        r = radius * math.sqrt(u) * rng.uniform(0.85, 1.05)
        f = min(r / radius, 1.0)
        y = base_y + height * (1.0 - f * f) * rng.uniform(0.75, 1.0)
        spot = Vector((math.cos(a) * r, y, math.sin(a) * r))
        dome_n = Vector((spot.x / max(radius, 1e-3), (spot.y - base_y) / max(height, 1e-3) * 0.9 + 0.35,
                         spot.z / max(radius, 1e-3))).normalized()
        axis = (dome_n + Vector((rng.uniform(-0.3, 0.3), rng.uniform(0.0, 0.3), rng.uniform(-0.3, 0.3)))).normalized()
        side = rotate(perpendicular_to(axis), axis, rng.uniform(0, math.tau))
        h = rng.uniform(*length)
        cell = rng.choices(cells, weights=weights)[0] if weights else rng.choice(cells)
        base = spot - axis * (h * 0.45)
        geo.card("foliage", cell, base, axis, side, h, h * 0.62, rng.random(), wind, dome_n,
                 sphere=(centre, radius + height, normal))


def perpendicular_to(v: Vector) -> Vector:
    other = Vector((1.0, 0.0, 0.0)) if abs(v.x) < 0.9 else Vector((0.0, 0.0, 1.0))
    return v.cross(other).normalized()


def heather() -> Tree:
    t = Tree("heather", 11, 0.42, "plants")
    rng = t.rng
    # A rounded cushion of short sprigs (rendered, herbs.py: wiry stems dense with scale leaves) in leaf, about one in
    # three in late, faded flower, with a few grass blades growing through it, as heath grows mixed (03,
    # 06); its middle and foot dark with the cushion's own shade.
    dome_sprigs(t.lods[0], rng, ["heather", "heather_dense"], 110, 0.34, 0.3, (0.13, 0.21), weights=[0.55, 0.45],
                normal=0.7)
    # Its rim: a few sprigs sprawling out low over the ground (the crowberry sprigs it once had there were the darkest
    # cell in the darkest place, and read as black fans).
    upright_cards(t.lods[0], rng, ["heather"], 6, 0.36, (0.16, 0.24), (0.8, 1.15), wind=(0.0, 0.4), bend=0.04,
                  sphere=(Vector((0.0, -0.2, 0.0)), 0.6, 0.6))
    upright_cards(t.lods[0], rng, ["grass", "hairgrass"], 3, 0.3, (0.28, 0.38), (0.1, 0.4), wind=(0.0, 1.0), bend=0.12)
    dome_sprigs(t.lods[1], rng, ["heather", "heather_dense"], 14, 0.32, 0.28, (0.26, 0.34), weights=[0.65, 0.35])
    for g in t.lods[:2]:
        g.shade(dome_occlusion(0.34, 0.3))
    return t


def dome_occlusion(radius: float, height: float):
    """A cushion's shade: by how deep a point is under the dome's surface (the cushion's middle and foot dark, about
    0.4), its rim and top, which see the sky, lit (a sprig sprawling out over the ground is in the open, not in a black
    hole under the cushion)."""
    import numpy as np

    def occ(pts):
        r = np.sqrt(pts[:, 0] ** 2 + pts[:, 2] ** 2) / radius
        surface = height * np.clip(1.0 - r * r, 0.0, 1.0)
        depth = np.clip(surface - pts[:, 1], 0.0, None)
        return np.clip(1.0 - 0.6 * np.clip(depth / (height * 0.7), 0.0, 1.0) ** 0.8, 0.4, 1.0)
    return occ


def crowberry() -> Tree:
    t = Tree("crowberry", 12, 0.16, "plants")
    rng = t.rng
    # An irregular mat of three or four lobes of sprawling sprigs lying low, a few sprigs sticking up; each lobe shades
    # as a low mound (its round normal), dark under and inside.
    lobes = []
    for k in range(4):
        a = k * math.tau / 4 + rng.uniform(-0.5, 0.5)
        r = rng.uniform(0.08, 0.32)
        lobes.append((Vector((math.cos(a) * r, 0.0, math.sin(a) * r)), rng.uniform(0.14, 0.28)))
    # Over each lobe, the mat itself drawn from above (mat_cards: the ground-contact round), with fewer sprigs round
    # and through it for its ragged edge and its height seen from the side.
    for centre, radius in lobes:
        sphere = (centre - UP * 0.12, radius + 0.1, 0.6)
        mat_cards(t.lods[0], rng, "mat_crowberry", 3, radius * 0.5, ((radius + 0.06) * 2.0, (radius + 0.1) * 2.3),
                  (0.06, 0.1), centre=centre, sphere=sphere)
        upright_cards(t.lods[0], rng, ["crowberry"], rng.randint(6, 8), radius, (0.2, 0.36), (0.95, 1.4),
                      wind=(0.0, 0.4), bend=0.06, centre=centre, sphere=sphere)
        mat_cards(t.lods[1], rng, "mat_crowberry", 1, radius * 0.3, ((radius + 0.08) * 2.2, (radius + 0.1) * 2.4),
                  (0.07, 0.09), centre=centre, sphere=sphere)
        upright_cards(t.lods[1], rng, ["crowberry"], 1, radius * 0.6, (0.36, 0.46), (1.05, 1.3), wind=(0.0, 0.4),
                      centre=centre, sphere=sphere)
    upright_cards(t.lods[0], rng, ["crowberry"], 5, 0.3, (0.16, 0.26), (0.1, 0.55), wind=(0.0, 0.5))
    for g in t.lods[:2]:
        g.shade(plant_occlusion(0.16, 0.55))
    occlude(t.lods[0], t.lods[:2], cell=0.05, sigma=0.7, floor=0.55)
    return t


def bilberry() -> Tree:
    """Bilberry: a loose, upright little shrub of green stems and light leaves, a third of them turning crimson, its
    sprays round a few stems shading as one mass, so it has an inside."""
    t = Tree("bilberry", 21, 0.32, "plants")
    rng = t.rng
    sphere = (Vector((0.0, 0.05, 0.0)), 0.3, 0.55)
    upright_cards(t.lods[0], rng, ["bilberry"], 22, 0.18, (0.2, 0.34), (0.0, 0.6), wind=(0.0, 0.7), sphere=sphere)
    upright_cards(t.lods[1], rng, ["bilberry"], 6, 0.12, (0.28, 0.36), (0.1, 0.45), wind=(0.0, 0.7), sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(0.32, 0.3))
    occlude(t.lods[0], t.lods[:2], cell=0.05, sigma=0.6, floor=0.55)
    return t


def lingonberry() -> Tree:
    """Lingonberry: a low, dense mat of glossy dark leaves with red berries, sprawling more than standing: the mat drawn
    from above, sprigs round its edge."""
    t = Tree("lingonberry", 22, 0.16, "plants")
    rng = t.rng
    sphere = (Vector((0.0, -0.1, 0.0)), 0.3, 0.55)
    # The mat from above (mat_cards), its sprigs standing out round and through it.
    mat_cards(t.lods[0], rng, "mat_lingonberry", 4, 0.14, (0.42, 0.56), (0.03, 0.06), sphere=sphere)
    upright_cards(t.lods[0], rng, ["lingonberry"], 18, 0.24, (0.12, 0.2), (0.75, 1.3), wind=(0.0, 0.4), bend=0.04,
                  sphere=sphere)
    mat_cards(t.lods[1], rng, "mat_lingonberry", 2, 0.1, (0.5, 0.58), (0.04, 0.06), sphere=sphere)
    upright_cards(t.lods[1], rng, ["lingonberry"], 2, 0.16, (0.2, 0.26), (0.6, 1.0), wind=(0.0, 0.4), sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(0.16, 0.35))
    occlude(t.lods[0], t.lods[:2], cell=0.05, sigma=0.6, floor=0.55)
    return t


def dwarfbirch() -> Tree:
    """Dwarf birch (Betula nana): a low, spreading bush half a metre high of thin dark twigs, its small round leaves
    turned red, orange and yellow: a few woody stems spreading from the base and clusters of leafy sprays along them,
    each cluster shading as a little mass, the bush's inside dark."""
    t = Tree("dwarfbirch", 24, 0.5, "plants")
    rng = t.rng
    stems = []
    for k in range(5):
        a = k * math.tau / 5 + rng.uniform(-0.4, 0.4)
        out = Vector((math.cos(a), 0.0, math.sin(a)))
        tip = out * rng.uniform(0.25, 0.42) + UP * rng.uniform(0.22, 0.42)
        stems.append((out, tip))
        t.lods[0].tube("bark", [Vector((0, -0.1, 0)), tip * 0.5 + UP * 0.03, tip], [0.012, 0.008, 0.004], 4,
                       lambda tt, p: (0.4 + 0.6 * tt, 0.05 + 0.3 * tt, 0.5, 0.0))
    for lod, per, scale in ((0, 1.0, 1.0), (1, 0.3, 1.6)):
        geo = t.lods[lod]
        for out, tip in stems:
            for c in range(3):
                f = 0.5 + 0.5 * c / 2
                centre = tip * f + Vector((rng.uniform(-0.05, 0.05), rng.uniform(-0.02, 0.04), rng.uniform(-0.05, 0.05)))
                sphere = (centre - UP * 0.08, 0.2, 0.6)
                n = max(1, round(rng.randint(4, 6) * per))
                for j in range(n):
                    d = (out * rng.uniform(0.2, 0.8) + UP * rng.uniform(0.3, 1.0) +
                         Vector((rng.uniform(-0.5, 0.5), 0, rng.uniform(-0.5, 0.5)))).normalized()
                    side = rotate(d.cross(UP).normalized() if abs(d.y) < 0.99 else Vector((1, 0, 0)), d,
                                  rng.uniform(-0.9, 0.9))
                    side = (side - d * side.dot(d)).normalized()
                    length = rng.uniform(0.16, 0.26) * scale
                    geo.card("foliage", "dwarfbirch", centre - d * length * 0.35, d, side, length, length * 0.5,
                             rng.random(), (0.3, 1.0), (out + UP).normalized(), sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(0.5, 0.45))
    occlude(t.lods[0], t.lods[:2], cell=0.06, sigma=0.8, floor=0.35)
    return t


def fern() -> Tree:
    """A fern's shuttlecock: fronds rising from a crown and arching out and over, each a strip bent along its arch
    and twisted a little about its rachis (not a flat card), so it has depth from every side; the inner ones more
    upright and shorter."""
    t = Tree("fern", 13, 0.7, "plants")
    rng = t.rng
    from textures import uv_rect
    u0, v0, u1, v1 = uv_rect("fern")
    for lod, count, segments in ((0, 11, 6), (1, 6, 3)):
        part = t.lods[lod].part("foliage")
        for k in range(count):
            a = k * 2.39996 + rng.uniform(-0.25, 0.25)
            out = Vector((math.cos(a), 0, math.sin(a)))
            inner = k < count // 3
            length = rng.uniform(0.62, 0.8) * (0.8 if inner else 1.0)
            rise = math.radians(rng.uniform(62, 75) if inner else rng.uniform(42, 60))
            droop = rng.uniform(0.55, 0.95) * (0.6 if inner else 1.0)
            twist = rng.uniform(-0.5, 0.5)
            side0 = out.cross(UP).normalized()
            rnd = rng.random()
            rows = []
            p = out * 0.03 + Vector((0, -0.03, 0))
            for i in range(segments + 1):
                f = i / segments
                d = (out * math.cos(rise - droop * f * f) + UP * math.sin(rise - droop * f * f)).normalized()
                if i > 0:
                    p = p + d * (length / segments)
                side = rotate(side0, d, twist * f)
                width = length * 0.5 * (0.55 + 0.45 * math.sin(math.pi * min(1.0, 0.15 + f * 0.85)))
                n = (side.cross(d)).normalized()
                if n.y < 0:
                    n = -n
                n = (n * 0.55 + out * 0.25 + UP * 0.5).normalized()
                rows.append((p.copy(), side, width, n, f))
            for i in range(segments):
                pa, sa, wa, na, fa = rows[i]
                pb, sb, wb, nb, fb = rows[i + 1]
                va, vb = v0 + (v1 - v0) * fa, v0 + (v1 - v0) * fb
                ca = (1.0, fa, rnd, 1.0)
                cb = (1.0, fb, rnd, 1.0)
                part.quad((pa - sa * wa * 0.5, pa + sa * wa * 0.5, pb + sb * wb * 0.5, pb - sb * wb * 0.5),
                          ((u0, va), (u1, va), (u1, vb), (u0, vb)), (na, na, nb, nb), (ca, ca, cb, cb))
    for g in t.lods[:2]:
        g.shade(plant_occlusion(0.7, 0.6))
    return t


def tussock(t: Tree, cells: list, count: int, height: tuple, radius: float, lean: tuple, seeds: int = 0,
            skirt: int = 4, dry_cell: str = "grass_dry", bend: float = 0.12, lod1: int = 4):
    """A clump of grass cards: `count` cards (each a rendered fan of blades, herbs.py) from within `radius` of its
    middle, crossing through it at every angle, of varied heights and leaning out a little, so from every side it is a
    dense tussock with a dark middle and a fringe of light tips; `seeds` taller cards of grass in seed over it; and a
    `skirt` of dry cards flopped out low round its foot, dead blades lying over the ground. They take the clump's round
    normal, so it shades as one lit-on-top mass."""
    rng = t.rng
    top = height[1]
    sphere = (Vector((0.0, -top * 0.35, 0.0)), top * 1.2, 0.55)
    upright_cards(t.lods[0], rng, cells, count, radius, height, lean, wind=(0.0, 1.0), bend=bend, sphere=sphere)
    if seeds:
        upright_cards(t.lods[0], rng, ["grass_seed"], seeds, radius * 0.6, (top * 1.1, top * 1.4), (0.05, 0.25),
                      wind=(0.0, 1.0), bend=0.05, sphere=sphere)
    if skirt:
        upright_cards(t.lods[0], rng, [dry_cell], skirt, radius * 1.5, (top * 0.45, top * 0.7), (1.05, 1.3),
                      wind=(0.0, 0.5), bend=0.03, sphere=sphere)
    upright_cards(t.lods[1], rng, cells, lod1, radius * 0.6, (height[0] * 1.1, top * 1.05), (0.05, 0.3),
                  wind=(0.0, 1.0), sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(top, radius + 0.15))
    occlude(t.lods[0], t.lods[:2], cell=0.04, sigma=0.5, floor=0.6)


def grass() -> Tree:
    """A grass tussock (Deschampsia cespitosa or Molinia, as the shore and the clearings have it): about forty
    centimetres of green blades drying to straw at their tips, dead ones among them, some culms in seed."""
    t = Tree("grass", 14, 0.45, "plants")
    tussock(t, ["grass", "grass", "grass_dry"], 18, (0.26, 0.48), 0.07, (0.0, 0.42), seeds=2, skirt=5)
    return t


def hairgrass() -> Tree:
    """Wavy hair-grass (Deschampsia flexuosa), the pine forest's and the heath's grass: a low, fine, dark tuft with
    wavy, silvery panicles over it."""
    t = Tree("hairgrass", 25, 0.36, "plants")
    tussock(t, ["hairgrass"], 12, (0.24, 0.38), 0.05, (0.0, 0.4), skirt=2, bend=0.06, lod1=3)
    return t


def sedge() -> Tree:
    """A sedge tussock (Carex) on the moist shore and in the crevices: broad, dark, keeled leaves arching right over."""
    t = Tree("sedge", 26, 0.42, "plants")
    tussock(t, ["sedge"], 10, (0.3, 0.46), 0.06, (0.15, 0.6), skirt=3, bend=0.16, lod1=3)
    return t


def fireweed() -> Tree:
    """Fireweed (Chamerion angustifolium) in a clearing in late September: a clone of tall stems a metre high, their
    leaves turned crimson, their tops white with fluff; each card a clump of three stems (herbs.py), crossed."""
    t = Tree("fireweed", 27, 1.2, "plants")
    rng = t.rng
    sphere = (Vector((0.0, 0.2, 0.0)), 1.0, 0.35)
    upright_cards(t.lods[0], rng, ["fireweed"], 6, 0.22, (0.95, 1.25), (0.0, 0.18), wind=(0.0, 1.0), bend=0.04,
                  sphere=sphere)
    upright_cards(t.lods[1], rng, ["fireweed"], 3, 0.15, (1.0, 1.2), (0.0, 0.12), wind=(0.0, 1.0), sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(1.2, 0.4))
    return t


def yarrow() -> Tree:
    """Yarrow (Achillea millefolium): feathery leaves low down and stiff stems with flat heads of faded flowers."""
    t = Tree("yarrow", 28, 0.45, "plants")
    rng = t.rng
    sphere = (Vector((0.0, 0.0, 0.0)), 0.5, 0.4)
    upright_cards(t.lods[0], rng, ["yarrow"], 5, 0.08, (0.34, 0.46), (0.0, 0.25), wind=(0.0, 1.0), sphere=sphere)
    upright_cards(t.lods[1], rng, ["yarrow"], 2, 0.05, (0.38, 0.46), (0.0, 0.2), wind=(0.0, 1.0), sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(0.45, 0.2))
    return t


def moss() -> Tree:
    """A low cushion: a lumpy dome with the moss cell laid over it from above (opaque, no cut-out)."""
    return cushion("moss", 15, "plants", "moss", 0.32, 0.12)


def reindeer() -> Tree:
    """Reindeer lichen (Cladonia stellaris; research 5.4): a pale grey-green cushion on the thin soil of the bare rock
    tops, the brightest thing on the ground; the ground atlas's lichen cell over a low lumpy dome."""
    return cushion("reindeer", 23, "ground", "lichen_reindeer", 0.24, 0.08)


def cushion(name: str, seed: int, atlas: str, cell: str, radius: float, height: float) -> Tree:
    """A low cushion: a lumpy dome `radius` across and `height` tall with the atlas cell laid over it from above."""
    t = Tree(name, seed, height, atlas)
    rng = t.rng
    from textures import uv_rect
    u0, v0, u1, v1 = uv_rect(cell)
    # An irregular outline (lobes of two, three and five round it) and a lumpy top, the same at both levels.
    phases = [rng.uniform(0, math.tau) for _ in range(5)]
    tall = height / 0.12

    def outline(a):
        return 1.0 + 0.22 * math.sin(2 * a + phases[0]) + 0.14 * math.sin(3 * a + phases[1]) + 0.07 * math.sin(5 * a + phases[2])

    for lod, (segments, rings) in ((0, (14, 4)), (1, (7, 1))):
        geo = t.lods[lod]
        part = geo.part("foliage")

        def point(ring, k):
            if ring == 0:
                return Vector((0.02, 0.11 * tall, -0.01))
            f = ring / rings
            a = k * math.tau / segments
            r = radius * f * outline(a)
            lump = 0.8 + 0.3 * math.sin(3 * a + phases[3]) * f + 0.15 * math.sin(a + phases[4])
            y = (0.12 * (1.0 - f ** 2.2) * lump - 0.03 * (f ** 4)) * tall
            return Vector((math.cos(a) * r, y, math.sin(a) * r))

        def uv(p):
            return (u0 + (u1 - u0) * (0.5 + p.x / (radius * 2.6)), v0 + (v1 - v0) * (0.5 + p.z / (radius * 2.6)))

        def normal(p):
            return (Vector((p.x, 0.0, p.z)) * 2.0 + UP * 0.4).normalized() if p.length > 0.02 else UP

        for ring in range(rings):
            for k in range(segments):
                a, b = point(ring, k), point(ring, k + 1)
                c, d = point(ring + 1, k + 1), point(ring + 1, k)
                col = lambda p: (1.0, 0.1, 0.5, 1.0)  # noqa: E731
                if ring == 0:
                    part.triangle((a, c, d), (uv(a), uv(c), uv(d)), (normal(a), normal(c), normal(d)), (col(a), col(c), col(d)))
                else:
                    part.quad((a, b, c, d), (uv(a), uv(b), uv(c), uv(d)), (normal(a), normal(b), normal(c), normal(d)),
                              (col(a), col(b), col(c), col(d)))
        geo.shade(lambda pts: 0.55 + 0.45 * (pts[:, 1] / height).clip(0, 1))
    return t


def juniper() -> Tree:
    """Common juniper: an upright, rather open shrub of grey-green prickly sprays, built as a tree is: five to seven
    grey stems rising from the foot and leaning out, each carrying clusters of sprays (rendered, herbs.py) along its
    upper two thirds, every cluster with its own round normal (lit on top, dark under) and the whole bush dark inside
    with its own occlusion, sky showing between the clusters."""
    t = Tree("juniper", 16, 1.7, "plants")
    rng = t.rng
    stems = []
    for k in range(rng.randint(5, 7)):
        a = k * math.tau / 6 + rng.uniform(-0.4, 0.4)
        out = Vector((math.cos(a), 0.0, math.sin(a)))
        height = rng.uniform(1.0, 1.6)
        top = out * rng.uniform(0.15, 0.4) + UP * height
        mid = out * rng.uniform(0.08, 0.2) + UP * height * 0.5
        stems.append((out, [Vector((0, -0.2, 0)), mid, top]))
        t.lods[0].tube("bark", [Vector((0, -0.2, 0)), mid, mid.lerp(top, 0.75)], [0.035, 0.022, 0.008], 5,
                       lambda tt, p: (0.4 + 0.6 * tt, 0.05 + 0.25 * tt, 0.5, 0.0))
    for lod, per, scale in ((0, 1.0, 1.0), (1, 0.22, 1.9)):
        geo = t.lods[lod]
        for out, path in stems:
            for c in range(5):
                f = 0.3 + 0.75 * (c + rng.uniform(0.0, 0.6)) / 5
                i = 0 if f < 0.5 else 1
                q = path[i].lerp(path[i + 1], min((f - 0.5 * i) / 0.5, 1.0))
                around = Vector((rng.uniform(-1, 1), 0, rng.uniform(-1, 1)))
                centre = q + around * 0.08 + out * rng.uniform(0.03, 0.12)
                size = 0.22 * (1.0 - 0.4 * f) + 0.1
                sphere = (centre - UP * size * 0.5, size * 1.4, 0.65)
                n = max(1, round(rng.randint(9, 12) * per))
                for j in range(n):
                    d = (out * rng.uniform(0.3, 0.9) + UP * rng.uniform(0.4, 1.0) +
                         Vector((rng.uniform(-0.6, 0.6), rng.uniform(-0.2, 0.2), rng.uniform(-0.6, 0.6)))).normalized()
                    side = rotate(d.cross(UP).normalized() if abs(d.y) < 0.99 else Vector((1, 0, 0)), d,
                                  rng.uniform(-0.9, 0.9))
                    side = (side - d * side.dot(d)).normalized()
                    length = rng.uniform(0.3, 0.44) * scale
                    geo.card("foliage", "juniper", centre - d * length * 0.4, d, side, length, length * 0.5, rng.random(),
                             (min(1.0, 0.2 + f * 0.5), min(1.0, 0.4 + f * 0.6)), (out * 0.8 + UP * 0.5).normalized(),
                             sphere=sphere)
    for g in t.lods[:2]:
        g.shade(plant_occlusion(1.6, 0.55))
    occlude(t.lods[0], t.lods[:2], cell=0.1, sigma=0.6, floor=0.3)
    return t


def hull_triangles(points: list[Vector]) -> list[tuple[Vector, Vector, Vector]]:
    """The convex hull of a handful of points, as its triangles (every triple with all the points on one side)."""
    tris = []
    count = len(points)
    for i in range(count):
        for j in range(i + 1, count):
            for k in range(j + 1, count):
                a, b, c = points[i], points[j], points[k]
                normal = (b - a).cross(c - a)
                if normal.length < 1e-9:
                    continue
                sides = [normal.dot(points[m] - a) for m in range(count) if m not in (i, j, k)]
                if all(s <= 1e-7 for s in sides) or all(s >= -1e-7 for s in sides):
                    tris.append((a, b, c))
    return tris


def stones() -> Tree:
    """Three to six granite stones, half sunk, for the rock shader (material `stone`): angular, as granite breaks and
    the frost splits it (DECISIONS 110), each the convex hull of a few points on a squat, lumpy block, its faces flat
    with a slight rounding of their normals toward the stone's middle (worn arrises), never a pebble's ball."""
    t = Tree("stones", 17, 0.3, "plants")
    rng = t.rng
    specs = []
    for k in range(rng.randint(4, 6)):
        size = rng.uniform(0.1, 0.35) if k else 0.34
        a = rng.uniform(0, math.tau)
        r = 0.0 if k == 0 else rng.uniform(0.25, 0.6)
        specs.append((Vector((math.cos(a) * r, 0, math.sin(a) * r)), size, rng.uniform(0, math.tau),
                      (rng.uniform(1.0, 1.35), rng.uniform(0.45, 0.7), rng.uniform(0.7, 1.0)), rng.randint(0, 10 ** 6)))
    for lod, corners in ((0, 13), (1, 7)):
        geo = t.lods[lod]
        part = geo.part("stone")
        for centre, size, turn, squash, seed in specs:
            shape = random.Random(seed)
            pts = []
            for i in range(corners):
                # Spread over a box rather than a ball, so the hull keeps big flat faces and sharp-ish corners.
                d = Vector((shape.uniform(-1, 1), shape.uniform(-1, 1), shape.uniform(-1, 1)))
                d = Vector((d.x * squash[0], d.y * squash[1], d.z * squash[2])) * size * shape.uniform(0.85, 1.0)
                d = rotate(d, UP, turn)
                if d.y < -size * 0.25:
                    d.y = -size * 0.25 + (d.y + size * 0.25) * 0.3
                pts.append(centre + d - UP * size * 0.18)
            middle = sum(pts, Vector()) / len(pts)
            for pa, pb, pc in hull_triangles(pts):
                n = (pb - pa).cross(pc - pa).normalized()
                if n.dot(pa - middle) < 0.0:
                    n = -n
                cols = []
                for p in (pa, pb, pc):
                    occ = 0.45 + 0.55 * smoothstep(-0.05, size * 0.5, p.y - centre.y + size * 0.18)
                    cols.append((occ, 0.0, (turn / math.tau) % 1.0, 1.0))
                normals = [(n * 0.85 + (p - middle).normalized() * 0.15).normalized() for p in (pa, pb, pc)]
                part.triangle((pa, pb, pc), ((pa.x, pa.z), (pb.x, pb.z), (pc.x, pc.z)), normals, cols)
    return t


def lying_patch(geo: Geo, rng, cells, spots, size, first: float, step: float, tilt: float, grid: int, reach: float):
    """Cards lying on the ground, one per spot (x, z), each `size` (min max) across, turned at random, cut from
    `cells` (square), in layers: the k-th card `first + k * step` above the ground and tipped by at most `tilt`
    degrees, so no two cross (no z-fighting). Each is a `grid` x `grid` sheet. Occlusion is 1, a little darker
    toward the patch's edge (`reach` from the middle); no wind."""
    from textures import uv_rect
    part = geo.part("foliage")
    for k, (x, z) in enumerate(spots):
        u0, v0, u1, v1 = uv_rect(rng.choice(cells))
        s = rng.uniform(*size)
        turn = rng.uniform(0, math.tau)
        axis = Vector((math.cos(turn), 0.0, math.sin(turn)))
        side = Vector((-axis.z, 0.0, axis.x))
        lean = rotate(UP, rotate(axis, UP, rng.uniform(0, math.tau)), math.radians(rng.uniform(0.0, tilt)))
        centre = Vector((x, first + k * step, z))
        rnd = rng.random()

        def corner(i, j):
            a, b = i / grid - 0.5, j / grid - 0.5
            p = centre + axis * (a * s) + side * (b * s)
            # Tipped as a plane through its centre.
            p.y = centre.y - (lean.x * (p.x - centre.x) + lean.z * (p.z - centre.z)) / max(lean.y, 0.5)
            uv = (u0 + (u1 - u0) * (a + 0.5), v0 + (v1 - v0) * (b + 0.5))
            edge = math.sqrt(p.x * p.x + p.z * p.z) / reach
            return p, uv, lean, (1.0 - 0.22 * smoothstep(0.45, 1.0, edge), 0.0, rnd, 1.0)

        for i in range(grid):
            for j in range(grid):
                c = [corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1)]
                part.quad([q[0] for q in c], [q[1] for q in c], [q[2] for q in c], [q[3] for q in c])


def lobed_spots(rng, count: int, radius: float) -> list:
    """`count` spots in an irregular patch: gathered round two or three lobes within `radius` of the middle."""
    lobes = [(rng.uniform(0, math.tau), rng.uniform(0.3, 0.6) * radius) for _ in range(rng.randint(2, 3))]
    spots = [(0.0, 0.0)]
    while len(spots) < count:
        a, r = lobes[len(spots) % len(lobes)]
        cx, cz = math.cos(a) * r, math.sin(a) * r
        b = rng.uniform(0, math.tau)
        d = rng.uniform(0.0, 0.45) * radius
        spots.append((cx * rng.uniform(0.4, 1.0) + math.cos(b) * d, cz * rng.uniform(0.4, 1.0) + math.sin(b) * d))
    return spots


def litter() -> Tree:
    """Fallen needles lying on the ground under the conifers, with cones and a twig or two in them: overlapping
    sheets cut from the ground atlas, all within 5 cm of the ground."""
    t = Tree("litter", 18, 0.05, "ground")
    rng = t.rng
    lying_patch(t.lods[0], rng, ["litter_pine", "litter_spruce"], lobed_spots(rng, 8, 0.65), (0.65, 0.85), 0.008,
                0.005, 0.2, 2, 0.85)
    lying_patch(t.lods[1], rng, ["litter_pine", "litter_spruce"], lobed_spots(rng, 4, 0.55), (0.85, 1.05), 0.01, 0.007,
                0.3, 1, 0.75)
    return t


def lichen() -> Tree:
    """Lichen crusting bare rock: reindeer-lichen cushions and leafy and map-lichen rosettes, in sheets lying within
    3 cm of the rock."""
    t = Tree("lichen", 19, 0.03, "ground")
    rng = t.rng
    lying_patch(t.lods[0], rng, ["lichen_reindeer", "lichen_rosettes", "lichen_rosettes"], lobed_spots(rng, 6, 0.4),
                (0.45, 0.6), 0.004, 0.004, 0.25, 2, 0.65)
    lying_patch(t.lods[1], rng, ["lichen_rosettes", "lichen_reindeer"], lobed_spots(rng, 3, 0.32), (0.55, 0.7), 0.005,
                0.005, 0.25, 1, 0.48)
    return t


PLANTS = {
    "heather": heather,
    "crowberry": crowberry,
    "fern": fern,
    "grass": grass,
    "moss": moss,
    "bilberry": bilberry,
    "lingonberry": lingonberry,
    "dwarfbirch": dwarfbirch,
    "hairgrass": hairgrass,
    "sedge": sedge,
    "fireweed": fireweed,
    "yarrow": yarrow,
    "reindeer": reindeer,
    "juniper": juniper,
    "stones": stones,
    "litter": litter,
    "lichen": lichen,
}
