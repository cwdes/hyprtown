"""The ground plants' atlas, rendered from modelled plants (the grass-depth round; twigs.py's method for the trees'
needles): grass blades, heather sprigs, crowberry, juniper, bilberry, lingonberry, a fern frond, wavy hair-grass,
a sedge, fireweed, yarrow, dwarf birch and grass in seed, each built blade by blade and leaf by leaf as real thin
geometry in Blender and rendered orthographically with Cycles three times (colour and coverage, camera-space normals,
ambient occlusion), as twigs.py renders the pine's tufts. So every blade has its own normals (a blade is folded along
its midrib, so it is lit on one half and shaded on the other), its colour runs along it (a grass blade pale at its
sheath, green along its length, drying to straw at its tip), dead and dry blades lie among the green ones, and the
clump's inside and base are dark with its own occlusion. Our own geometry and renders: nothing downloaded is in the
pixels.

The atlas is 2048 x 4096, 4 x 4 cells of 512 x 1024 (textures.CELLS, the same grid as the painted atlas it replaced,
so every card maps as before): each cell shows its plant from the side, its base at the bottom middle, `HEIGHT` metres
from the cell's foot to its top (the cell half as wide). One cell is drawn from above instead (the ground-contact round,
DECISIONS 133): its top half a crowberry mat, its bottom half a lingonberry mat, each MAT metres across, for the cards
those mats lie under (plants.py), so a mat seen from a few paces off reads as a mat, not as sprays stood on end. Linear
colours throughout (the render's emission; the view transform writes sRGB). Deterministic: fixed seeds and samples.

  build_cells(out_dir, ["mats"])   # renders only the named cells into the atlas as it is (build.py --splice)
"""
from __future__ import annotations

import math
import os
import random
import tempfile

import bpy
import numpy as np
from mathutils import Vector

import twigs
from paint import pad, write_png
from twigs import Mesh, mix, perp, rot

CELL_W, CELL_H = 512, 1024
SAMPLES = 24
DOWN = Vector((0.0, -1.0, 0.0))
UP = Vector((0.0, 1.0, 0.0))
VIEW = Vector((0.0, 0.0, 1.0))


def smooth(a: float, b: float, x: float) -> float:
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def vary(color, rng: random.Random, amount: float = 0.12):
    return tuple(c * rng.uniform(1.0 - amount, 1.0 + amount) for c in color)


# ---- primitives -----------------------------------------------------------------------------------------------------

def blade(m: Mesh, rng: random.Random, base: Vector, direction: Vector, length: float, width: float, color,
          arch: float = 0.4, fold: float = 0.35, twist: float = 0.0, segments: int = 10, kink: float = -1.0,
          taper: float = 0.7, sheath: float = 0.12, out: Vector | None = None):
    """A grass blade (or a sedge's leaf) from `base`: a strip `width` wide at its widest, tapering to a point, its
    path leaving along `direction` and arching over under its weight (`arch`: how far it turns toward the ground by its
    tip), folded along its midrib (`fold`, a V seen end-on: lit on one half, shaded on the other, the midrib a keel)
    and turning about its length by `twist` (radians by the tip). `color(t)` gives its colour along it (0 at the base).
    `kink` (0..1, or < 0 for none): where a dead blade has broken and its outer part hangs down."""
    d = direction.normalized()
    outward = out if out is not None else Vector((d.x, 0.0, d.z))
    if outward.length < 1e-3:
        outward = Vector((rng.uniform(-1, 1), 0.0, rng.uniform(-1, 1)))
    outward.normalize()
    pts = [base.copy()]
    dirs = [d]
    step = length / segments
    for i in range(1, segments + 1):
        f = i / segments
        bent = (d + outward * (arch * f * f * 1.3) + DOWN * (arch * f ** 2.2)).normalized()
        if 0.0 <= kink <= f:
            bent = (outward * 0.35 + DOWN * 1.0 + Vector((rng.uniform(-0.2, 0.2), 0, rng.uniform(-0.2, 0.2)))).normalized()
        pts.append(pts[-1] + bent * step)
        dirs.append(bent)
    # The blade's face: across the path, facing about the viewer at first, turning by `twist` along it.
    side0 = d.cross(VIEW)
    if side0.length < 1e-3:
        side0 = perp(d)
    side0 = rot(side0.normalized(), d, rng.uniform(-1.2, 1.2))
    rows = []
    for i, (p, t) in enumerate(zip(pts, dirs)):
        f = i / segments
        side = rot(side0, t, twist * f)
        side = (side - t * side.dot(t)).normalized()
        normal = side.cross(t).normalized()
        w = width * min(1.0, 0.55 + f / max(sheath, 1e-3) * 0.45) * (1.0 - f) ** taper + width * 0.04 * (1.0 - f)
        half = side * (w * 0.5)
        keel = normal * (-fold * w * 0.5)
        col = color(f)
        a = len(m.verts)
        m.verts.extend([p - half, p + keel, p + half])
        edge = tuple(c * 0.92 for c in col)
        m.cols.extend([edge, tuple(c * 1.06 for c in col), edge])
        rows.append(a)
    for i in range(segments):
        a, b = rows[i], rows[i + 1]
        m.faces.append((a, a + 1, b + 1, b))
        m.faces.append((a + 1, a + 2, b + 2, b + 1))
    return pts


def stem(m: Mesh, rng: random.Random, start: Vector, direction: Vector, length: float, radius: tuple, color,
         wander: float = 0.05, droop: float = 0.0, steps: int = 8, sides: int = 4, toward: Vector | None = None):
    """A stem or twig: a thin tube along a path that wanders a little (and droops by `droop`, or bends toward
    `toward`), tapering from radius[0] to radius[1]. Returns its points."""
    pts = [start.copy()]
    d = direction.normalized()
    for i in range(steps):
        d = (d + Vector((rng.uniform(-wander, wander), rng.uniform(-wander, wander) * 0.5, rng.uniform(-wander, wander)))
             + DOWN * droop + (toward * 0.12 if toward is not None else Vector())).normalized()
        pts.append(pts[-1] + d * (length / steps))
    m.prism(pts, [radius[0] + (radius[1] - radius[0]) * i / steps for i in range(steps + 1)], color, sides=sides, tip=False)
    return pts


def at(pts: list, f: float):
    """The point `f` (0..1) along a path, and its direction there."""
    n = len(pts) - 1
    i = min(int(f * n), n - 1)
    t = f * n - i
    return pts[i].lerp(pts[i + 1], t), (pts[i + 1] - pts[i]).normalized()


def berry(m: Mesh, centre: Vector, radius: float, color, axis: Vector = UP):
    """A round berry: a short tube round `axis` swelling to `radius`, closed at both ends."""
    a = axis.normalized()
    rings = 7
    angles = [math.pi * (k + 0.5) / rings for k in range(rings)]
    pts = [centre - a * radius * math.cos(t) for t in angles]
    m.prism(pts, [radius * math.sin(t) for t in angles], color, sides=8, tip=False)


def flat_leaf(m: Mesh, base: Vector, along: Vector, face: Vector, length: float, width: float, color,
              shape: str = "ovate", fold: float = 0.15, teeth: float = 0.0, curl: float = 0.0, steps: int = 8,
              vein: float = 1.12):
    """A leaf from `base` along `along`, its blade facing `face`: `shape` ovate (widest a third up, pointed),
    obovate (widest beyond its middle, rounded), round, or lanceolate (long, narrow, pointed); folded along its midrib
    by `fold`, its edge toothed by `teeth` (a share of its half-width), its tip curling back by `curl` (radians). The
    midrib is a little lighter (`vein`)."""
    a = along.normalized()
    side = face.cross(a)
    side = side.normalized() if side.length > 1e-4 else perp(a)
    n = a.cross(side).normalized()

    def half_width(t: float) -> float:
        if shape == "obovate":
            h = math.sin(math.pi * min(1.0, t ** 0.75)) ** 0.6 * (0.35 + 0.65 * t ** 0.5)
        elif shape == "round":
            h = math.sqrt(max(0.0, 1.0 - (2.0 * t - 1.0) ** 2))
        elif shape == "lanceolate":
            h = math.sin(math.pi * min(1.0, t * 1.1)) ** 0.8 * (1.0 - t) ** 0.3
        else:
            h = math.sin(math.pi * min(1.0, t * 1.35) ** 0.8) * (1.0 - t) ** 0.35
        return h * width * 0.5

    rib, right, left = [], [], []
    for k in range(steps + 1):
        t = k / steps
        bend = rot(a, side, -curl * t * t)
        mid = base + bend * (length * t)
        h = half_width(t) * ((1.0 + teeth) if (k % 2 and 0 < k < steps) else (1.0 - teeth * 0.5))
        for sign, row in ((1, right), (-1, left)):
            row.append(len(m.verts))
            m.verts.append(mid + side * (sign * h) + n * (h * fold))
            m.cols.append(color)
        rib.append(len(m.verts))
        m.verts.append(mid)
        m.cols.append(tuple(c * vein for c in color))
    for k in range(steps):
        m.faces.append((rib[k], right[k], right[k + 1], rib[k + 1]))
        m.faces.append((rib[k], rib[k + 1], left[k + 1], left[k]))


def needle(m: Mesh, base: Vector, direction: Vector, length: float, radius: float, color, curl: float = 0.0,
           axis: Vector | None = None):
    """A short needle or scale leaf: a three-sided prism curling a little, to a point."""
    d = direction.normalized()
    q1 = base + d * (length * 0.5)
    c = axis if axis is not None else perp(d)
    q2 = q1 + rot(d, c, curl) * (length * 0.5)
    m.prism([base, q1, q2], [radius, radius * 0.9, radius * 0.25], color, sides=3, tip=False)


# ---- grasses --------------------------------------------------------------------------------------------------------

GREEN = ((0.085, 0.150, 0.036), (0.110, 0.175, 0.045), (0.070, 0.125, 0.034), (0.120, 0.160, 0.050))
SHEATH = (0.11, 0.10, 0.05)
STRAW = ((0.42, 0.34, 0.16), (0.36, 0.29, 0.13), (0.48, 0.40, 0.20))
DEAD = ((0.24, 0.19, 0.12), (0.30, 0.25, 0.17), (0.19, 0.16, 0.12))


def blade_colors(rng: random.Random, dry: float):
    """A grass blade's colour along it: pale at the sheath, green, drying to straw toward the tip (from somewhere
    between half way and the tip); a dead blade straw or grey-brown its whole length, darker at its base."""
    if rng.random() < dry:
        body = vary(rng.choice(STRAW + DEAD), rng, 0.15)
        foot = mix(body, (0.12, 0.10, 0.06), 0.4)
        return lambda t: mix(foot, body, smooth(0.0, 0.3, t))
    green = vary(rng.choice(GREEN), rng, 0.15)
    tip = vary(rng.choice(STRAW + DEAD[:1]), rng, 0.12)
    turn = rng.uniform(0.5, 0.95)
    return lambda t: mix(mix(SHEATH, green, smooth(0.0, 0.18, t)), tip, smooth(turn, 1.0, t) * 0.95)


def tussock(m: Mesh, rng: random.Random, count: int, height: tuple, width: tuple, spread: float, dry: float,
            arch: tuple = (0.15, 0.7), lean: float = 0.32, base_radius: float = 0.025, fold: float = 0.35,
            colors=blade_colors, broken: float = 0.12):
    """A clump of blades from a small base: most rising and arching out, the longer the more, varied in height, some
    dry and some dead (broken over), so the clump has a dense, dark middle and a fringe of light tips."""
    for k in range(count):
        a = rng.uniform(0, math.tau)
        r = base_radius * math.sqrt(rng.random())
        base = Vector((math.cos(a) * r, 0.0, math.sin(a) * r * 0.8))
        out_a = a + rng.uniform(-0.6, 0.6)
        out = Vector((math.cos(out_a), 0.0, math.sin(out_a)))
        tilt = abs(rng.gauss(0.0, lean)) + 0.03
        direction = (UP * math.cos(tilt) + out * math.sin(tilt)).normalized()
        length = rng.uniform(*height) * (1.0 - 0.35 * min(tilt / 1.2, 1.0))
        dead = rng.random() < broken
        # Keep every tip inside the cell's width.
        if abs(base.x + direction.x * length * 0.8) > spread:
            direction = Vector((math.copysign(spread / (length * 0.8), direction.x) * 0.8, direction.y, direction.z)).normalized()
        blade(m, rng, base, direction, length, rng.uniform(*width), colors(rng, 1.0 if dead else dry),
              arch=rng.uniform(*arch) * (length / max(height[1], 1e-3)), fold=fold, twist=rng.uniform(-1.2, 1.2),
              kink=rng.uniform(0.45, 0.75) if dead else -1.0, out=out)


def panicle(m: Mesh, rng: random.Random, base: Vector, direction: Vector, length: float, color_stem, color_spikelet,
            open_: float = 0.5, wavy: float = 0.0, count: int = 14, spikelet: float = 0.005):
    """A flowering culm: a thin stem rising and nodding, ending in an open, airy panicle of hair-thin branches with a
    small spikelet at each tip (`wavy`: the hair-grass's crinkled branches)."""
    pts = stem(m, rng, base, direction, length, (0.0014, 0.0008), color_stem, wander=0.03, droop=0.012, steps=10, sides=3)
    for k in range(count):
        f = 0.62 + 0.38 * (k + rng.random()) / count
        p, t = at(pts, min(f, 0.99))
        around = rot(perp(t), t, k * 2.39996)
        d = (t * math.cos(open_) + around * math.sin(open_) * rng.uniform(0.6, 1.0)).normalized()
        branch_len = length * rng.uniform(0.06, 0.16) * (1.25 - f)
        branch = [p]
        for i in range(4):
            d = (d + DOWN * 0.08 + perp(d) * (wavy * (1 if i % 2 else -1))).normalized()
            branch.append(branch[-1] + d * (branch_len / 4))
        m.prism(branch, [0.0008, 0.0007, 0.00065, 0.0006, 0.00055], color_stem, sides=3, tip=False)
        for q in branch[2:]:
            needle(m, q, (d + Vector((rng.uniform(-0.3, 0.3), 0, rng.uniform(-0.3, 0.3)))).normalized(),
                   spikelet * rng.uniform(0.8, 1.2), spikelet * 0.25, vary(color_spikelet, rng, 0.15))
    # The culm's top spikelets.
    for k in range(3):
        needle(m, pts[-1], (pts[-1] - pts[-2]).normalized(), spikelet, spikelet * 0.25, color_spikelet)


def cell_grass(rng):
    """A tussock of grass (Deschampsia cespitosa, Molinia, as the shore and the clearings have them) from the side: 70
    blades 2.5 to 4.5 mm wide, green with straw tips, a fifth of them dry and some dead and broken over."""
    m = Mesh()
    tussock(m, rng, 110, (0.18, 0.46), (0.0028, 0.0048), 0.22, 0.2, arch=(0.3, 1.0))
    return m, 0.5


def cell_grass_dry(rng):
    """The same in late autumn: mostly straw and dead blades, a little green low down, two culms gone to seed."""
    m = Mesh()
    tussock(m, rng, 85, (0.16, 0.42), (0.0028, 0.0045), 0.22, 0.65, broken=0.25)
    for k in range(2):
        panicle(m, rng, Vector((rng.uniform(-0.01, 0.01), 0, 0)), Vector((rng.uniform(-0.15, 0.15), 1, 0)),
                rng.uniform(0.38, 0.46), (0.30, 0.25, 0.12), (0.40, 0.33, 0.17), open_=0.45, count=10)
    return m, 0.5


def cell_hairgrass(rng):
    """Wavy hair-grass (Deschampsia flexuosa, the pine forest's grass): a dense tuft of hair-fine, dark green leaves,
    curling, and wavy hair-thin panicles with silvery-purple spikelets, faded to straw-silver by late September."""
    m = Mesh()
    tussock(m, rng, 140, (0.1, 0.24), (0.0019, 0.0025), 0.2, 0.12, arch=(0.3, 0.9), lean=0.45, fold=0.1,
            broken=0.06)
    for k in range(5):
        panicle(m, rng, Vector((rng.uniform(-0.015, 0.015), 0, rng.uniform(-0.01, 0.01))),
                Vector((rng.uniform(-0.4, 0.4), 1, rng.uniform(-0.2, 0.2))), rng.uniform(0.24, 0.38),
                (0.20, 0.13, 0.10), rng.choice(((0.36, 0.30, 0.26), (0.30, 0.22, 0.24), (0.42, 0.37, 0.28))),
                open_=0.8, wavy=0.35, count=20, spikelet=0.0045)
    return m, 0.48


def cell_sedge(rng):
    """A sedge (Carex): fewer, broader leaves (4 to 6 mm), keeled, arching right over, a darker glaucous green with
    brown tips, two or three brown flower spikes on stiff stems."""
    m = Mesh()
    sedge_green = ((0.050, 0.085, 0.040), (0.060, 0.095, 0.050), (0.045, 0.075, 0.035))

    def colors(r, dry):
        if r.random() < dry:
            body = vary(r.choice(DEAD + STRAW[:1]), r, 0.12)
            return lambda t: body
        g = vary(r.choice(sedge_green), r, 0.12)
        tip = vary((0.22, 0.15, 0.08), r, 0.15)
        turn = r.uniform(0.6, 0.95)
        return lambda t: mix(mix((0.16, 0.14, 0.07), g, smooth(0.0, 0.15, t)), tip, smooth(turn, 1.0, t))

    tussock(m, rng, 46, (0.24, 0.44), (0.0045, 0.0065), 0.23, 0.15, arch=(0.6, 1.2), lean=0.4, fold=0.7, colors=colors,
            broken=0.1)
    for k in range(3):
        pts = stem(m, rng, Vector((rng.uniform(-0.01, 0.01), 0, 0)), Vector((rng.uniform(-0.2, 0.2), 1, 0)),
                   rng.uniform(0.22, 0.32), (0.0012, 0.0008), (0.10, 0.11, 0.05), wander=0.03, steps=6, sides=3)
        for j in range(3):
            p, t = at(pts, 0.8 + j * 0.09)
            d = (t + perp(t) * rng.uniform(-0.4, 0.4)).normalized()
            m.prism([p, p + d * 0.014], [0.0013, 0.0009], (0.10, 0.065, 0.035), sides=5, tip=True)
    return m, 0.48


def cell_grass_seed(rng):
    """Grass in seed: four culms rising out of a tussock, nodding, each with an open straw-coloured panicle, and a few
    long blades round their feet."""
    m = Mesh()
    tussock(m, rng, 14, (0.08, 0.2), (0.0025, 0.0035), 0.2, 0.5)
    for k in range(4):
        panicle(m, rng, Vector((rng.uniform(-0.02, 0.02), 0, rng.uniform(-0.01, 0.01))),
                Vector((rng.uniform(-0.25, 0.25), 1, rng.uniform(-0.2, 0.2))), rng.uniform(0.42, 0.56),
                (0.32, 0.27, 0.13), rng.choice(((0.44, 0.37, 0.19), (0.38, 0.31, 0.17), (0.34, 0.28, 0.20))),
                open_=0.5, count=26, spikelet=0.007)
    return m, 0.6


# ---- dwarf shrubs ---------------------------------------------------------------------------------------------------

HEATHER_LEAF = ((0.105, 0.120, 0.048), (0.120, 0.130, 0.052), (0.090, 0.108, 0.042))
HEATHER_TIP = (0.19, 0.17, 0.07)
HEATHER_STEM = (0.11, 0.055, 0.032)
HEATHER_FLOWER = ((0.30, 0.14, 0.24), (0.24, 0.11, 0.19), (0.36, 0.19, 0.29))
HEATHER_FADED = ((0.20, 0.12, 0.10), (0.16, 0.10, 0.085))


def leafy_shoot(m: Mesh, rng: random.Random, pts: list, leaf_len: float, spacing: float, color, tip, angle=(18, 32),
                radius: float = 0.00045):
    """Clothes a path in tiny scale leaves in opposite pairs, each pair turned a quarter from the last (heather's four
    ranks), pressed close along it and paler toward its tip."""
    total = sum((pts[i + 1] - pts[i]).length for i in range(len(pts) - 1))
    count = max(2, int(total / spacing))
    for k in range(count):
        f = (k + 0.5) / count
        p, t = at(pts, f)
        around = rot(perp(t), t, (k % 2) * math.pi * 0.5 + rng.uniform(-0.2, 0.2))
        col = mix(vary(color, rng, 0.15), tip, smooth(0.65, 1.0, f) * 0.8)
        for sign in (-1, 1):
            e = math.radians(rng.uniform(*angle))
            d = (t * math.cos(e) + around * sign * math.sin(e)).normalized()
            needle(m, p + around * sign * radius * 1.5, d, leaf_len * rng.uniform(0.8, 1.15), radius, col, 0.15)


def heather_sprig(m: Mesh, rng: random.Random, base: Vector, direction: Vector, length: float, flowers: float,
                  faded: float):
    """A heather sprig: a wiry red-brown stem with short leafy side shoots all along it, every shoot clothed in tiny
    scale leaves; on `flowers` of its branches small bells along their upper part, `faded` of them gone over."""
    main = stem(m, rng, base, direction, length, (0.0008, 0.0004), HEATHER_STEM, wander=0.08, steps=8, sides=4)
    branches = [main]
    for k in range(rng.randint(6, 9)):
        p, t = at(main, rng.uniform(0.15, 0.75))
        around = rot(perp(t), t, rng.uniform(0, math.tau))
        d = (t * 0.75 + around * 0.6).normalized()
        branches.append(stem(m, rng, p, d, length * rng.uniform(0.3, 0.55), (0.0006, 0.0003), HEATHER_STEM,
                             wander=0.1, steps=5, sides=3))
    green = rng.choice(HEATHER_LEAF)
    for b in branches:
        leafy_shoot(m, rng, b, 0.003, 0.0011, green, HEATHER_TIP, angle=(12, 24), radius=0.0006)
        # Short leafy side shoots crowding along it: the sprig's dense fuzz, hiding the stem.
        total = sum((b[i + 1] - b[i]).length for i in range(len(b) - 1))
        for k in range(int(total / 0.0028)):
            p, t = at(b, rng.uniform(0.05, 0.97))
            around = rot(perp(t), t, rng.uniform(0, math.tau))
            d = (t * 0.7 + around * 0.7).normalized()
            short = [p, p + d * rng.uniform(0.006, 0.016)]
            leafy_shoot(m, rng, short, 0.0026, 0.001, green, HEATHER_TIP, angle=(10, 22), radius=0.00055)
        if rng.random() < flowers:
            side = rot(perp(main[1] - main[0]), (main[1] - main[0]).normalized(), rng.uniform(0, math.tau))
            for k in range(int(total / 0.0018)):
                f = rng.uniform(0.45, 0.97)
                p, t = at(b, f)
                around = (side + rot(perp(t), t, rng.uniform(0, math.tau)) * 0.6).normalized()
                col = rng.choice(HEATHER_FADED) if rng.random() < faded else rng.choice(HEATHER_FLOWER)
                bell = (around * 0.8 + DOWN * 0.3 + t * 0.2).normalized()
                q = p + around * 0.0015
                m.prism([q, q + bell * 0.003], [0.0014, 0.0018], vary(col, rng, 0.12), sides=5, tip=True)


def cell_heather(rng):
    """A heather sprig in leaf (most of a cushion's): olive-bronze, wiry, dense with scale leaves."""
    m = Mesh()
    for k in range(3):
        heather_sprig(m, rng, Vector((rng.uniform(-0.01, 0.01), 0, rng.uniform(-0.01, 0.01))),
                      Vector((rng.uniform(-0.25, 0.25), 1, rng.uniform(-0.2, 0.2))), rng.uniform(0.15, 0.2), 0.0, 0.0)
    return m, 0.22


def cell_heather_dense(rng):
    """A heather sprig in late flower: the bells along its upper branches dull mauve, half gone over to rust."""
    m = Mesh()
    for k in range(3):
        heather_sprig(m, rng, Vector((rng.uniform(-0.01, 0.01), 0, rng.uniform(-0.01, 0.01))),
                      Vector((rng.uniform(-0.25, 0.25), 1, rng.uniform(-0.2, 0.2))), rng.uniform(0.15, 0.2), 1.0, 0.4)
    return m, 0.22


CROWBERRY_LEAF = ((0.036, 0.062, 0.030), (0.044, 0.072, 0.034), (0.032, 0.056, 0.027))
CROWBERRY_TIP = (0.10, 0.13, 0.05)
CROWBERRY_STEM = (0.09, 0.04, 0.025)


def cell_crowberry(rng):
    """Crowberry (Empetrum): sprawling red-brown stems crowded with short needle-like leaves standing out all round,
    dark, almost black-green, paler at the growing tips, a few glossy black berries."""
    m = Mesh()
    for s in range(14):
        a = rng.uniform(-0.9, 0.9)
        d = Vector((math.sin(a), math.cos(a), rng.uniform(-0.4, 0.4)))
        pts = stem(m, rng, Vector((rng.uniform(-0.02, 0.02), 0, rng.uniform(-0.02, 0.02))), d, rng.uniform(0.12, 0.26),
                   (0.0009, 0.0005), CROWBERRY_STEM, wander=0.12, droop=0.03, steps=8)
        shoots = [pts]
        for k in range(rng.randint(1, 3)):
            p, t = at(pts, rng.uniform(0.3, 0.7))
            shoots.append(stem(m, rng, p, (t + perp(t) * rng.uniform(-0.8, 0.8)).normalized(), rng.uniform(0.04, 0.09),
                               (0.0006, 0.0004), CROWBERRY_STEM, wander=0.12, steps=4, sides=3))
        for b in shoots:
            total = sum((b[i + 1] - b[i]).length for i in range(len(b) - 1))
            count = int(total / 0.0006)
            col = rng.choice(CROWBERRY_LEAF)
            for k in range(count):
                f = (k + 0.5) / count
                p, t = at(b, f)
                around = rot(perp(t), t, k * 2.39996)
                e = math.radians(rng.uniform(45, 80) * (1.0 - 0.4 * smooth(0.85, 1.0, f)))
                needle(m, p, t * math.cos(e) + around * math.sin(e), rng.uniform(0.005, 0.007), 0.0009,
                       mix(vary(col, rng, 0.15), CROWBERRY_TIP, smooth(0.75, 1.0, f) * 0.8), -0.2)
        for k in range(rng.randint(0, 2)):
            p, t = at(pts, rng.uniform(0.3, 0.8))
            berry(m, p + perp(t) * 0.004, 0.0026, (0.012, 0.010, 0.014))
    return m, 0.3


JUNIPER_NEEDLE = ((0.040, 0.068, 0.042), (0.050, 0.080, 0.052), (0.034, 0.058, 0.038))
JUNIPER_BLOOM = (0.11, 0.14, 0.12)


def juniper_twig(m: Mesh, rng: random.Random, pts: list, needle_len: tuple):
    """Juniper's prickly needles in whorls of three every few millimetres, spreading forward, grey-green with a pale
    stomatal band (some lighter)."""
    total = sum((pts[i + 1] - pts[i]).length for i in range(len(pts) - 1))
    count = max(2, int(total / 0.004))
    col = rng.choice(JUNIPER_NEEDLE)
    for k in range(count):
        f = (k + 0.5) / count
        p, t = at(pts, f)
        for j in range(3):
            around = rot(perp(t), t, j * math.tau / 3 + k * 0.6)
            e = math.radians(rng.uniform(38, 58))
            c = mix(vary(col, rng, 0.12), JUNIPER_BLOOM, rng.uniform(0.0, 0.25))
            needle(m, p, t * math.cos(e) + around * math.sin(e), rng.uniform(*needle_len) * (0.7 + 0.3 * min(f * 4, 1)),
                   0.0006, c, 0.1)


def cell_juniper(rng):
    """A juniper spray: a twig with side twigs, prickly needles in whorls of three all round, a few dusty blue berries."""
    m = Mesh()
    main = stem(m, rng, Vector((0, 0, 0)), Vector((rng.uniform(-0.1, 0.1), 1, 0)), 0.36, (0.0025, 0.001),
                (0.14, 0.10, 0.07), wander=0.05, steps=8)
    twigs_ = [main]
    for k in range(13):
        p, t = at(main, 0.1 + 0.85 * (k + rng.random()) / 13)
        side = Vector((1 if k % 2 else -1, 0, rng.uniform(-0.5, 0.5)))
        twig = stem(m, rng, p, (t * 0.8 + side * 0.6).normalized(), rng.uniform(0.08, 0.16) * (1.1 - 0.5 * k / 13),
                    (0.0012, 0.0006), (0.14, 0.10, 0.07), wander=0.08, steps=4, sides=3)
        twigs_.append(twig)
        for j in range(2):
            q, tq = at(twig, rng.uniform(0.3, 0.7))
            twigs_.append(stem(m, rng, q, (tq + perp(tq) * rng.uniform(-0.8, 0.8)).normalized(), rng.uniform(0.03, 0.06),
                               (0.0008, 0.0005), (0.14, 0.10, 0.07), wander=0.1, steps=3, sides=3))
    for b in twigs_:
        juniper_twig(m, rng, b, (0.01, 0.016))
    for k in range(4):
        b = rng.choice(twigs_[1:])
        p, t = at(b, rng.uniform(0.3, 0.9))
        berry(m, p + perp(t) * 0.006, 0.0035, rng.choice(((0.07, 0.09, 0.16), (0.09, 0.11, 0.17), (0.06, 0.10, 0.05))))
    return m, 0.4


BILBERRY_LEAF = ((0.080, 0.150, 0.030), (0.100, 0.175, 0.040), (0.065, 0.130, 0.028))
BILBERRY_AUTUMN = ((0.34, 0.05, 0.035), (0.42, 0.12, 0.03), (0.28, 0.06, 0.05))
BILBERRY_STEM = (0.040, 0.080, 0.025)


def cell_bilberry(rng):
    """Bilberry (Vaccinium myrtillus): green, angled stems branching zigzag from the base, light-green ovate leaves
    finely toothed and alternating along them, a third of them already turning crimson and orange (late September),
    a few blue-black berries left."""
    m = Mesh()
    for s in range(8):
        a = rng.uniform(-0.35, 0.35)
        pts = stem(m, rng, Vector((rng.uniform(-0.03, 0.03), 0, rng.uniform(-0.02, 0.02))),
                   Vector((math.sin(a), 1, rng.uniform(-0.3, 0.3))), rng.uniform(0.18, 0.3), (0.0012, 0.0006),
                   BILBERRY_STEM, wander=0.18, steps=7)
        branches = [pts]
        for k in range(rng.randint(2, 4)):
            p, t = at(pts, rng.uniform(0.3, 0.8))
            branches.append(stem(m, rng, p, (t + perp(t) * rng.choice((-1, 1)) * 0.9).normalized(),
                                 rng.uniform(0.05, 0.11), (0.001, 0.0006), BILBERRY_STEM, wander=0.2, steps=4, sides=3))
        for b in branches:
            total = sum((b[i + 1] - b[i]).length for i in range(len(b) - 1))
            count = max(2, int(total / 0.011))
            for k in range(count):
                f = 0.2 + 0.8 * (k + rng.random() * 0.5) / count
                p, t = at(b, min(f, 0.98))
                around = rot(perp(t), t, k * math.pi + rng.uniform(-0.5, 0.5))
                along = (t * 0.6 + around * 0.8).normalized()
                face = (VIEW * rng.uniform(0.2, 1.0) + UP * 0.6 + around * 0.3).normalized()
                col = vary(rng.choice(BILBERRY_LEAF), rng, 0.12)
                if rng.random() < 0.33:
                    col = mix(col, rng.choice(BILBERRY_AUTUMN), rng.uniform(0.5, 1.0))
                size = rng.uniform(0.018, 0.03)
                flat_leaf(m, p, along, face, size, size * rng.uniform(0.52, 0.62), col, "ovate", 0.18, teeth=0.06)
            if rng.random() < 0.3:
                p, t = at(b, rng.uniform(0.3, 0.8))
                berry(m, p + DOWN * 0.005, 0.0035, (0.015, 0.018, 0.04))
    return m, 0.36


LINGON_LEAF = ((0.030, 0.066, 0.024), (0.040, 0.080, 0.030), (0.027, 0.058, 0.023))
LINGON_STEM = (0.10, 0.065, 0.04)


def cell_lingonberry(rng):
    """Lingonberry (Vaccinium vitis-idaea): low woody stems crowded with glossy, dark, rounded leaves, their edges
    rolled, and clusters of red berries at the tips."""
    m = Mesh()
    for s in range(8):
        a = rng.uniform(-0.6, 0.6)
        pts = stem(m, rng, Vector((rng.uniform(-0.03, 0.03), 0, rng.uniform(-0.02, 0.02))),
                   Vector((math.sin(a), 1, rng.uniform(-0.3, 0.3))), rng.uniform(0.08, 0.17), (0.0011, 0.0006),
                   LINGON_STEM, wander=0.12, steps=6)
        total = sum((pts[i + 1] - pts[i]).length for i in range(len(pts) - 1))
        count = max(3, int(total / 0.005))
        for k in range(count):
            f = 0.15 + 0.85 * (k + 0.5) / count
            p, t = at(pts, min(f, 0.98))
            around = rot(perp(t), t, k * 2.39996)
            along = (t * 0.5 + around * 0.85).normalized()
            face = (VIEW * rng.uniform(0.2, 1.0) + UP * 0.7 + around * 0.3).normalized()
            size = rng.uniform(0.010, 0.016)
            flat_leaf(m, p, along, face, size, size * rng.uniform(0.6, 0.7), vary(rng.choice(LINGON_LEAF), rng, 0.15),
                      "obovate", -0.25, vein=1.25)
        if rng.random() < 0.55:
            tip, t = at(pts, 0.99)
            for k in range(rng.randint(2, 5)):
                off = Vector((rng.uniform(-1, 1), rng.uniform(-0.5, 0.5), rng.uniform(-1, 1))).normalized() * 0.006
                berry(m, tip + off + t * 0.004, 0.0034, vary((0.40, 0.02, 0.025), rng, 0.15))
    return m, 0.22


DWARF_BIRCH = ((0.36, 0.07, 0.03), (0.46, 0.16, 0.03), (0.42, 0.30, 0.05), (0.10, 0.16, 0.035), (0.30, 0.04, 0.035))
DWARF_TWIG = (0.075, 0.035, 0.028)


def cell_dwarfbirch(rng):
    """Dwarf birch (Betula nana): a tangle of thin dark red-brown twigs zigzagging up, small round leaves with
    rounded teeth on short stalks, turned in late September to red, orange and yellow, a few still green."""
    m = Mesh()
    for s in range(6):
        a = rng.uniform(-0.6, 0.6)
        pts = stem(m, rng, Vector((rng.uniform(-0.02, 0.02), 0, rng.uniform(-0.02, 0.02))),
                   Vector((math.sin(a), 1, rng.uniform(-0.3, 0.3))), rng.uniform(0.18, 0.3), (0.0022, 0.0008),
                   DWARF_TWIG, wander=0.22, steps=8)
        branches = [pts]
        for k in range(rng.randint(2, 4)):
            p, t = at(pts, rng.uniform(0.25, 0.8))
            branches.append(stem(m, rng, p, (t + perp(t) * rng.choice((-1, 1)) * 1.0).normalized(),
                                 rng.uniform(0.04, 0.1), (0.0011, 0.0005), DWARF_TWIG, wander=0.25, steps=4, sides=3))
        tone = rng.random()
        for b in branches:
            total = sum((b[i + 1] - b[i]).length for i in range(len(b) - 1))
            count = max(2, int(total / 0.012))
            for k in range(count):
                f = 0.15 + 0.85 * (k + rng.random() * 0.5) / count
                p, t = at(b, min(f, 0.98))
                around = rot(perp(t), t, k * math.pi + rng.uniform(-0.6, 0.6))
                q = p + (around * 0.8 + t * 0.4).normalized() * 0.004
                along = (t * 0.4 + around * 0.9).normalized()
                face = (VIEW * rng.uniform(0.2, 1.0) + UP * 0.5 + around * 0.3).normalized()
                pick = DWARF_BIRCH[min(int((tone * 0.6 + rng.random() * 0.4) * len(DWARF_BIRCH)), len(DWARF_BIRCH) - 1)]
                size = rng.uniform(0.008, 0.014)
                flat_leaf(m, q, along, face, size, size * rng.uniform(0.9, 1.05), vary(pick, rng, 0.15), "round", 0.15,
                          teeth=0.12, steps=10)
    return m, 0.36


# ---- herbs ----------------------------------------------------------------------------------------------------------

FERN_GREEN = ((0.060, 0.120, 0.030), (0.075, 0.140, 0.034), (0.050, 0.100, 0.026))
FERN_BROWN = ((0.26, 0.15, 0.06), (0.32, 0.20, 0.08))


def cell_fern(rng):
    """A fern frond seen from above, its base at the bottom: a rachis with alternating pinnae, longest low down and
    shortening to the tip, each a row of small rounded pinnules angled down from the frond's plane, so it has a ridge
    and furrows; its tip and a few pinnae browning."""
    m = Mesh()
    length = 0.62
    rachis = [Vector((0, length * i / 12, 0.004 * math.sin(i * 0.4))) for i in range(13)]
    m.prism(rachis, [0.0022 - 0.0016 * i / 12 for i in range(13)], (0.08, 0.10, 0.03), sides=4, tip=False)
    brown = rng.uniform(0.0, 0.2)
    pos, side = 0.08, 1
    while pos < 0.97:
        p, t = at(rachis, pos)
        reach = 0.15 * math.sin(math.pi * min(1.0, (pos + 0.05) / 1.0)) ** 0.7 * (1.0 - 0.45 * pos) + 0.008
        d = Vector((side * 0.92, 0.4, 0.0)).normalized()
        pinna = [p + d * reach * i / 5 + Vector((0, 0, -0.012 * (i / 5) ** 2)) for i in range(6)]
        m.prism(pinna, [0.0008] * 6, (0.08, 0.10, 0.03), sides=3, tip=False)
        green = vary(rng.choice(FERN_GREEN), rng, 0.1)
        if rng.random() < brown or pos > 0.9:
            green = mix(green, rng.choice(FERN_BROWN), rng.uniform(0.4, 0.9))
        n = max(3, int(reach / 0.0055))
        for k in range(n):
            f = (k + 0.5) / n
            q, dq = at(pinna, f)
            size = (1.0 - f * 0.6) * 0.011 + 0.003
            for s2 in (-1, 1):
                out = Vector((-dq.y, dq.x, 0.0)) * s2
                along = (dq * 0.45 + out * 0.9).normalized()
                face = Vector((0, 0, 1)) + out * 0.35 * -1 + dq * 0.1
                flat_leaf(m, q, along, face.normalized(), size, size * 0.85, mix(green, (0.12, 0.17, 0.05), f * 0.4),
                          "obovate", 0.2, steps=6)
        pos += 0.042
        side = -side
    return m, 0.66


FIREWEED_LEAF = ((0.30, 0.04, 0.05), (0.22, 0.03, 0.06), (0.38, 0.10, 0.04), (0.10, 0.12, 0.04), (0.16, 0.10, 0.03))


def fireweed_stem(m: Mesh, rng: random.Random, base: Vector, h: float):
    """One fireweed stem: reddish, its long narrow leaves in a spiral (crimson and wine-red low down, green-bronze
    higher), and at its top the thin pods split open, spilling white silky fluff."""
    pts = stem(m, rng, base, Vector((rng.uniform(-0.08, 0.08), 1, rng.uniform(-0.05, 0.05))), h, (0.0035, 0.0016),
               (0.20, 0.06, 0.05), wander=0.025, steps=12, sides=5)
    count = 30
    for k in range(count):
        f = 0.08 + 0.64 * k / count
        p, t = at(pts, f)
        around = rot(perp(t), t, k * 2.39996)
        along = (t * 0.45 + around * 0.9).normalized()
        face = (VIEW * rng.uniform(0.2, 1.0) + UP * 0.4 + around * 0.3).normalized()
        length = rng.uniform(0.11, 0.17) * (1.0 - 0.45 * f)
        col = rng.choice(FIREWEED_LEAF[:3]) if f < 0.45 or rng.random() < 0.35 else rng.choice(FIREWEED_LEAF[3:])
        flat_leaf(m, p, along, face, length, length * rng.uniform(0.2, 0.26), vary(col, rng, 0.15), "lanceolate", 0.3,
                  curl=rng.uniform(0.3, 0.9), steps=8, vein=1.2)
    for k in range(22):
        f = 0.74 + 0.25 * k / 22
        p, t = at(pts, min(f, 0.99))
        around = rot(perp(t), t, k * 2.39996)
        d = (t * 0.7 + around * 0.7).normalized()
        pod = [p, p + d * 0.025, p + (d + DOWN * 0.1).normalized() * 0.055]
        m.prism(pod, [0.0014, 0.0012, 0.0007], (0.22, 0.07, 0.06), sides=4, tip=False)
        if rng.random() < 0.75:
            tip = pod[-1]
            for j in range(16):
                hair = (d + Vector((rng.uniform(-1, 1), rng.uniform(-0.3, 1), rng.uniform(-1, 1)))).normalized()
                needle(m, tip, hair, rng.uniform(0.015, 0.03), 0.0005, vary((0.62, 0.62, 0.60), rng, 0.08), 0.8)


def cell_fireweed(rng):
    """Fireweed (Chamerion angustifolium) in late September: a clump of three tall stems from one root, the leaves
    turned crimson and wine-red, the tops gone to white fluff."""
    m = Mesh()
    for k in range(3):
        fireweed_stem(m, rng, Vector((rng.uniform(-0.04, 0.04), 0, rng.uniform(-0.03, 0.03))), rng.uniform(0.8, 1.18))
    return m, 1.25


def cell_yarrow(rng):
    """Yarrow (Achillea millefolium): a few feathery, finely cut leaves low down, and two or three stiff stems each with
    a flat-topped cluster of tiny flower heads, white faded to cream and brown by late September."""
    m = Mesh()
    green = (0.055, 0.09, 0.035)
    for k in range(12):
        a = rng.uniform(-1.1, 1.1)
        leaf_pts = stem(m, rng, Vector((rng.uniform(-0.01, 0.01), 0, rng.uniform(-0.01, 0.01))),
                        Vector((math.sin(a), 0.9, rng.uniform(-0.4, 0.4))), rng.uniform(0.09, 0.17), (0.0012, 0.0005),
                        green, wander=0.1, droop=0.04, steps=6, sides=3)
        total = sum((leaf_pts[i + 1] - leaf_pts[i]).length for i in range(len(leaf_pts) - 1))
        for j in range(int(total / 0.0018)):
            p, t = at(leaf_pts, (j + 0.5) / int(total / 0.0018))
            for s2 in (-1, 1):
                d = (t * 0.3 + perp(t) * s2).normalized()
                needle(m, p, d, rng.uniform(0.006, 0.011), 0.0007, vary(green, rng, 0.15), 0.4)
    for k in range(4):
        top = rng.uniform(0.26, 0.42)
        pts = stem(m, rng, Vector((rng.uniform(-0.01, 0.01), 0, 0)), Vector((rng.uniform(-0.12, 0.12), 1, 0)), top,
                   (0.0016, 0.001), (0.10, 0.12, 0.06), wander=0.02, steps=8, sides=4)
        for j in range(3):
            p, t = at(pts, 0.25 + 0.2 * j)
            d = (t * 0.5 + perp(t) * rng.choice((-1, 1))).normalized()
            short = [p, p + d * 0.04]
            for i in range(10):
                q, dq = at(short, (i + 0.5) / 10)
                for s2 in (-1, 1):
                    needle(m, q, (dq * 0.4 + perp(dq) * s2).normalized(), 0.004, 0.0003, green, 0.3)
        head = pts[-1]
        for j in range(40):
            r = 0.03 * math.sqrt(rng.random())
            a = rng.uniform(0, math.tau)
            q = head + Vector((math.cos(a) * r, rng.uniform(-0.004, 0.004) - r * 0.25, math.sin(a) * r))
            m.prism([head + (q - head) * 0.3, q], [0.0003, 0.0003], (0.12, 0.13, 0.07), sides=3, tip=False)
            col = rng.choice(((0.62, 0.60, 0.52), (0.50, 0.45, 0.34), (0.34, 0.27, 0.18)))
            m.prism([q, q + UP * 0.002], [0.0028, 0.0024], vary(col, rng, 0.08), sides=6, tip=True)
    return m, 0.48


# ---- mats, from above ---------------------------------------------------------------------------------------------------

MAT = 0.62


def _lying(m: Mesh) -> Mesh:
    """A mat built with Y up turned to face the camera (Y to +Z), for a render from above."""
    m.verts = [Vector((v.x, -v.z, v.y)) for v in m.verts]
    return m


def mat_crowberry(rng):
    """A crowberry mat from above: sprawling shoots radiating from a few rooting points and lying over each other,
    crowded with short needle-like leaves standing out all round, almost black-green, the growing tips paler, red-brown
    stems showing at the mat's ragged edge, a few black berries."""
    m = Mesh()
    # Lobes round the middle (the mat's outline ragged), shoots crowding out over each other from all over it.
    phases = [rng.uniform(0, math.tau) for _ in range(3)]

    def reach(a):
        return 0.21 * (1.0 + 0.2 * math.sin(2 * a + phases[0]) + 0.14 * math.sin(3 * a + phases[1]) + 0.08 * math.sin(5 * a + phases[2]))

    for s in range(230):
        a = rng.uniform(0, math.tau)
        r = reach(a) * math.sqrt(rng.uniform(0.0, 0.8))
        heading = a + rng.uniform(-0.9, 0.9) if rng.random() < 0.7 else rng.uniform(0, math.tau)
        d = Vector((math.cos(heading), rng.uniform(0.02, 0.25), math.sin(heading)))
        start = Vector((math.cos(a) * r, rng.uniform(0.0, 0.035), math.sin(a) * r))
        pts = stem(m, rng, start, d, rng.uniform(0.05, 0.13) * min(1.0, (reach(a) - r) / 0.08 + 0.4),
                   (0.0008, 0.0005), CROWBERRY_STEM, wander=0.2, droop=0.04, steps=6)
        shoots = [pts]
        for k in range(rng.randint(1, 3)):
            p, t = at(pts, rng.uniform(0.3, 0.75))
            side = Vector((-t.z, 0.0, t.x)) * rng.choice((-1.0, 1.0))
            shoots.append(stem(m, rng, p, (t + side * rng.uniform(0.4, 1.0) + UP * 0.1).normalized(),
                               rng.uniform(0.04, 0.09), (0.0006, 0.0004), CROWBERRY_STEM, wander=0.15, steps=4, sides=3))
        for b in shoots:
            total = sum((b[i + 1] - b[i]).length for i in range(len(b) - 1))
            count = int(total / 0.0007)
            col = rng.choice(CROWBERRY_LEAF)
            for k in range(count):
                f = (k + 0.5) / count
                if f < 0.12:
                    continue
                p, t = at(b, f)
                around = rot(perp(t), t, k * 2.39996)
                e = math.radians(rng.uniform(45, 80) * (1.0 - 0.4 * smooth(0.85, 1.0, f)))
                needle(m, p, t * math.cos(e) + around * math.sin(e), rng.uniform(0.005, 0.007), 0.0009,
                       mix(vary(col, rng, 0.15), CROWBERRY_TIP, smooth(0.78, 1.0, f) * 0.75), -0.2)
        if rng.random() < 0.07:
            p, t = at(pts, rng.uniform(0.3, 0.8))
            berry(m, p + UP * 0.004, 0.0026, (0.012, 0.010, 0.014))
    return _lying(m)


def mat_lingonberry(rng):
    """A lingonberry mat from above: low woody stems creeping out from the middle, crowded with glossy, dark, rounded
    leaves turned up to the sky (their paler undersides showing at a curl), clusters of red berries at some tips."""
    m = Mesh()
    for s in range(140):
        a = rng.uniform(0, math.tau)
        r = 0.2 * math.sqrt(rng.uniform(0.0, 1.0))
        start = Vector((math.cos(a) * r, rng.uniform(0.0, 0.03), math.sin(a) * r))
        heading = a + rng.uniform(-1.4, 1.4)
        pts = stem(m, rng, start, Vector((math.cos(heading), rng.uniform(0.1, 0.4), math.sin(heading))),
                   rng.uniform(0.05, 0.12) * min(1.0, (0.24 - r) / 0.08 + 0.3), (0.0011, 0.0006), LINGON_STEM,
                   wander=0.18, droop=0.03, steps=5)
        total = sum((pts[i + 1] - pts[i]).length for i in range(len(pts) - 1))
        count = max(4, int(total / 0.0045))
        for k in range(count):
            f = 0.1 + 0.9 * (k + 0.5) / count
            p, t = at(pts, min(f, 0.98))
            around = rot(perp(t), t, k * 2.39996)
            along = (t * 0.45 + around * 0.9).normalized()
            face = (UP * 1.0 + around * 0.35 + Vector((rng.uniform(-0.3, 0.3), 0.0, rng.uniform(-0.3, 0.3)))).normalized()
            size = rng.uniform(0.010, 0.016)
            flat_leaf(m, p, along, face, size, size * rng.uniform(0.6, 0.7), vary(rng.choice(LINGON_LEAF), rng, 0.15),
                      "obovate", -0.25, vein=1.25)
        if rng.random() < 0.07:
            tip, t = at(pts, 0.99)
            for k in range(rng.randint(2, 5)):
                off = Vector((rng.uniform(-1, 1), rng.uniform(0.0, 0.6), rng.uniform(-1, 1))).normalized() * 0.006
                berry(m, tip + off + UP * 0.004, 0.0034, vary((0.40, 0.02, 0.025), rng, 0.15))
    return _lying(m)


def render_mats(work: str):
    """The mats cell: CELL_W x CELL_H, the crowberry mat over the lingonberry mat, each a square seen from above."""
    color = np.zeros((CELL_H, CELL_W, 3), np.float32)
    alpha = np.zeros((CELL_H, CELL_W), np.float32)
    normal = np.zeros((CELL_H, CELL_W, 3), np.float32)
    normal[..., 2] = 1.0
    for k, builder in enumerate((mat_crowberry, mat_lingonberry)):
        mesh = builder(random.Random(5600 + k * 41))
        twigs.SAMPLES = SAMPLES
        c, a, n = twigs.render_mesh(mesh, MAT, CELL_W, work, builder.__name__)
        color[k * CELL_W:(k + 1) * CELL_W] = c
        alpha[k * CELL_W:(k + 1) * CELL_W] = a
        normal[k * CELL_W:(k + 1) * CELL_W] = n
    return color, alpha, normal


# ---- rendering ------------------------------------------------------------------------------------------------------

def render_cell(mesh: Mesh, height: float, work: str, tag: str, ao_distance: float = 0.05, ao_share: float = 0.55):
    """One cell, CELL_W x CELL_H pixels showing `height` metres from its foot (the plant's base, at the bottom middle)
    to its top: (sRGB colour with `ao_share` of the occlusion in it, alpha, tangent-space normal), row 0 at the top."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.obj("herb")
    scene = twigs._scene(height)
    scene.cycles.samples = SAMPLES
    scene.render.resolution_x = CELL_W
    scene.render.resolution_y = CELL_H
    scene.camera.location = (0.0, height * 0.5 - height * 0.006, 3.0)
    passes = {}
    for kind in ("color", "normal", "ao"):
        ob.data.materials.clear()
        material = twigs._material(kind)
        if kind == "ao":
            for node in material.node_tree.nodes:
                if node.type == "AMBIENT_OCCLUSION":
                    node.inputs["Distance"].default_value = ao_distance
        ob.data.materials.append(material)
        passes[kind] = twigs._render(os.path.join(work, f"{tag}_{kind}.png"))
    alpha = passes["color"][..., 3]
    solid = alpha > 1e-3
    color = passes["color"][..., :3]
    normal = twigs._linear(passes["normal"][..., :3]) * 2.0 - 1.0
    ao = twigs._linear(passes["ao"][..., 0])
    color = np.where(solid[..., None], color * ((1.0 - ao_share) + ao_share * ao[..., None]), 0.0)
    normal = np.where(solid[..., None], normal * 0.8 + np.array([0.0, 0.0, 0.2], np.float32), np.array([0.0, 0.0, 1.0]))
    normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-4)
    color = pad(color, alpha > 0.3)
    # A clear margin round the cell (no blade cut off by it, no bleeding into a neighbour as the mipmaps shrink); the
    # foot keeps a narrower one, where the plant meets the ground.
    ys = np.arange(CELL_H, dtype=np.float32)[:, None] + 0.5
    xs = np.arange(CELL_W, dtype=np.float32)[None, :] + 0.5
    edge = np.minimum(np.minimum(xs, CELL_W - xs), np.minimum(ys, (CELL_H - ys) * 3.0))
    alpha = alpha * np.clip((edge - 4.0) / 10.0, 0.0, 1.0)
    print(f"ATLAS cell {tag}: {len(mesh.faces)} faces, {height:.3f} m, coverage {alpha.mean():.2f}")
    return np.clip(color, 0, 1), np.clip(alpha, 0, 1), normal


# The cells in the atlas's order (textures.CELLS "plants"): a builder returning (mesh, height in metres), or "mats" (the
# two mats from above, render_mats()). The AO's reach in metres for each (a grass clump's inside darkens over a few centimetres; heather's
# over less).
CELLS = [
    (cell_heather, 0.012), (cell_heather_dense, 0.012), (cell_crowberry, 0.015), (cell_fern, 0.03),
    (cell_grass, 0.05), (cell_grass_dry, 0.05), (cell_juniper, 0.03), ("mats", 0.0),
    (cell_bilberry, 0.03), (cell_lingonberry, 0.025), (cell_hairgrass, 0.04), (cell_sedge, 0.05),
    (cell_fireweed, 0.05), (cell_yarrow, 0.03), (cell_dwarfbirch, 0.03), (cell_grass_seed, 0.05),
]


def build(out_dir, moss_painter=None):
    """Renders the plants atlas to <out_dir>/plants_albedo.png and _normal.png."""
    columns = 4
    W, H = CELL_W * columns, CELL_H * 4
    color = np.zeros((H, W, 3), np.float32)
    alpha = np.zeros((H, W), np.float32)
    normal = np.zeros((H, W, 3), np.float32)
    normal[..., 2] = 1.0
    with tempfile.TemporaryDirectory(prefix="agora_herbs_") as work:
        for index, (builder, reach) in enumerate(CELLS):
            column, row = index % columns, index // columns
            y0, x0 = row * CELL_H, column * CELL_W
            if builder == "mats":
                c, a, n = render_mats(work)
            else:
                mesh, height = builder(random.Random(5200 + index * 37))
                c, a, n = render_cell(mesh, height, work, builder.__name__, ao_distance=reach)
            color[y0:y0 + CELL_H, x0:x0 + CELL_W] = c
            alpha[y0:y0 + CELL_H, x0:x0 + CELL_W] = a
            normal[y0:y0 + CELL_H, x0:x0 + CELL_W] = n
    rgba = np.concatenate([color, alpha[..., None]], axis=-1)
    write_png(str(out_dir / "plants_albedo.png"), (rgba * 255.0 + 0.5).astype(np.uint8))
    write_png(str(out_dir / "plants_normal.png"), (np.clip(normal * 0.5 + 0.5, 0, 1) * 255.0 + 0.5).astype(np.uint8))
    print(f"ATLAS plants: {W}x{H} rendered")


def build_cells(out_dir, names):
    """Renders only the named cells (a builder's name without "cell_", or "mats") into <out_dir>'s plants atlas as it
    is, leaving every other cell's pixels as they were."""
    names = set(names)
    albedo_path, normal_path = out_dir / "plants_albedo.png", out_dir / "plants_normal.png"

    def load(path):
        image = bpy.data.images.load(str(path))
        image.colorspace_settings.name = "Non-Color"
        w, h = image.size
        pixels = np.array(image.pixels[:], np.float32).reshape(h, w, 4)[::-1].copy()
        bpy.data.images.remove(image)
        return pixels

    rgba = load(albedo_path)
    normal = load(normal_path)[..., :3]
    columns = 4
    with tempfile.TemporaryDirectory(prefix="agora_herbs_") as work:
        for index, (builder, reach) in enumerate(CELLS):
            name = builder if isinstance(builder, str) else builder.__name__.removeprefix("cell_")
            if name not in names:
                continue
            column, row = index % columns, index // columns
            y0, x0 = row * CELL_H, column * CELL_W
            if builder == "mats":
                c, a, n = render_mats(work)
            else:
                mesh, height = builder(random.Random(5200 + index * 37))
                c, a, n = render_cell(mesh, height, work, builder.__name__, ao_distance=reach)
            rgba[y0:y0 + CELL_H, x0:x0 + CELL_W, :3] = c
            rgba[y0:y0 + CELL_H, x0:x0 + CELL_W, 3] = a
            normal[y0:y0 + CELL_H, x0:x0 + CELL_W] = np.clip(n * 0.5 + 0.5, 0, 1)
    write_png(str(albedo_path), (np.clip(rgba, 0, 1) * 255.0 + 0.5).astype(np.uint8))
    write_png(str(normal_path), (np.clip(normal, 0, 1) * 255.0 + 0.5).astype(np.uint8))
    print(f"ATLAS plants: spliced {', '.join(sorted(names))}")
