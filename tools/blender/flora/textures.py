"""The foliage atlases, painted needle by needle (paint.py): Scots pine, Norway spruce, birch, and the ground
plants.

Each atlas is a grid of cells. A spray cell's base (where it attaches to its branch) is at the bottom centre and it
grows up the image; a clump or rosette cell is centred. CELLS names every cell and says where it is, so the meshes
(trees.py, plants.py) map their cards by name. Sizes: the pine and spruce atlases 1024 x 1024 (2 x 2 cells of
512, a cell about 0.55 m across), the plants 2048 x 4096 (4 x 4 cells of 512 x 1024, rendered: herbs.py).
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np

from paint import Atlas, Canvas, srgb

# name: (atlas, cell index)
CELLS = {
    # The pine's first two cells are each four quarters (twigs.py): branch-end tufts, and sprigs of rising shoots.
    **{f"pine_tuft_{k}": ("pine", 0, k) for k in range(4)}, **{f"pine_brush_{k}": ("pine", 1, k) for k in range(4)},
    "pine_clump": ("pine", 2), "pine_rosette": ("pine", 3),
    "spruce_frond": ("spruce", 0), "spruce_curtain": ("spruce", 1), "spruce_clump": ("spruce", 2),
    "spruce_rosette": ("spruce", 3),
    "heather": ("plants", 0), "heather_dense": ("plants", 1), "crowberry": ("plants", 2), "fern": ("plants", 3),
    "grass": ("plants", 4), "grass_dry": ("plants", 5), "juniper": ("plants", 6),
    # The mats cell, drawn from above (herbs.render_mats): a crowberry mat over a lingonberry mat. The moss model (never
    # placed: the ground paints its moss) still maps to the whole cell.
    "mat_crowberry": ("plants", 7, "top"), "mat_lingonberry": ("plants", 7, "bottom"), "moss": ("plants", 7),
    "bilberry": ("plants", 8), "lingonberry": ("plants", 9), "hairgrass": ("plants", 10), "sedge": ("plants", 11),
    "fireweed": ("plants", 12), "yarrow": ("plants", 13), "dwarfbirch": ("plants", 14), "grass_seed": ("plants", 15),
    "litter_pine": ("ground", 0), "litter_spruce": ("ground", 1), "lichen_reindeer": ("ground", 2),
    "lichen_rosettes": ("ground", 3),
    "birch_spray": ("birch", 0), "birch_shoot": ("birch", 1), "birch_clump": ("birch", 2), "birch_rosette": ("birch", 3),
}
LAYOUT = {"pine": (2048, 2048, 2, 2), "spruce": (2048, 2048, 2, 2), "plants": (2048, 4096, 4, 4),
          "ground": (1024, 1024, 2, 2), "birch": (2048, 2048, 2, 2)}


def atlas_of(cell: str) -> str:
    return CELLS[cell][0]


def uv_rect(cell: str) -> tuple[float, float, float, float]:
    name, index, *quarter = CELLS[cell]
    w, h, columns, rows = LAYOUT[name]
    u0, v0, u1, v1 = _rect(index, columns, rows)
    if quarter and isinstance(quarter[0], str):
        # Half of the cell: its top or bottom half (v is up).
        dv = (v1 - v0) * 0.5
        return (u0, v0 + dv, u1, v1) if quarter[0] == "top" else (u0, v0, u1, v0 + dv)
    if quarter:
        # A quarter of the cell: 0 and 1 its top half (v is up), 2 and 3 its bottom half.
        k = quarter[0]
        du, dv = (u1 - u0) * 0.5, (v1 - v0) * 0.5
        u0, v0 = u0 + du * (k % 2), v0 + dv * (1 - k // 2)
        u1, v1 = u0 + du, v0 + dv
    return u0, v0, u1, v1


_cell_meta: dict = {}
FOLDER = Path(__file__).resolve().parent.parent.parent.parent / "assets" / "nordic" / "flora" / "textures"


def cell_meta(cell: str) -> dict:
    """A rendered cell's size in metres and its outline (twigs.py's <atlas>_cells.json: corners as fractions of the
    cell, v up), or {} for a painted one."""
    name, index, *quarter = CELLS[cell]
    if name not in _cell_meta:
        path = FOLDER / f"{name}_cells.json"
        _cell_meta[name] = json.loads(path.read_text()) if path.exists() else {}
    entry = _cell_meta[name].get(str(index), {})
    if quarter and isinstance(entry, list):
        return entry[quarter[0]]
    return entry if isinstance(entry, dict) else {}


def _rect(index: int, columns: int, rows: int):
    column, row = index % columns, index // columns
    return (column / columns, 1.0 - (row + 1) / rows, (column + 1) / columns, 1.0 - row / rows)


def heading(angle: float) -> np.ndarray:
    """A direction in the image for `angle` radians from straight up, clockwise (y down)."""
    return np.array([math.sin(angle), -math.cos(angle)], np.float32)


def jitter(color, rng, amount=0.08, hue=0.04):
    c = np.asarray(color, np.float32) * rng.uniform(1.0 - amount, 1.0 + amount)
    c = c + np.array([rng.uniform(-hue, hue), rng.uniform(-hue, hue) * 0.6, rng.uniform(-hue, hue)], np.float32) * 0.5
    return np.clip(c, 0.0, 1.0)


def polyline(start, angle, length, steps, curl, rng, wobble=0.04):
    """Points along a gently curving path from `start`, `angle` from up, turning by `curl` radians over its length."""
    points = [np.asarray(start, np.float32)]
    a = angle
    step = length / steps
    for _ in range(steps):
        a += curl / steps + rng.uniform(-wobble, wobble)
        points.append(points[-1] + heading(a) * step)
    return points


def along(points, f):
    """The point and direction a fraction `f` of the way along a polyline."""
    n = len(points) - 1
    x = min(max(f, 0.0), 0.9999) * n
    i = int(x)
    t = x - i
    p = points[i] * (1 - t) + points[i + 1] * t
    d = points[i + 1] - points[i]
    return p, d / max(np.linalg.norm(d), 1e-6)


def draw_path(c: Canvas, points, r0, r1, c0, c1, shade=0.4):
    n = len(points) - 1
    for i in range(n):
        f0, f1 = i / n, (i + 1) / n
        c.stroke(points[i], points[i + 1], r0 + (r1 - r0) * f0, r0 + (r1 - r0) * f1,
                 np.asarray(c0) * (1 - f0) + np.asarray(c1) * f0, np.asarray(c0) * (1 - f1) + np.asarray(c1) * f1, shade)


# ---- Scots pine -------------------------------------------------------------------------------------------------

PINE_BASE = srgb(48, 70, 54)
PINE_TIP = srgb(106, 130, 96)
PINE_BLUE = srgb(84, 112, 104)
PINE_TWIG = srgb(122, 84, 56)
PINE_BUD = srgb(132, 92, 60)


def needle_brush(c: Canvas, rng, pts, needle, elevation, base, tip, scale=1.0, spacing=1.6, bare=0.0, tip_tuft=0.0,
                 twig=None, twig_r=2.0, new=None, width=1.1, depth_bias=0.0, curl=2.5):
    """Needles all round a twig, seen from the side: each leaves the twig at `elevation` degrees (min, max) from its
    axis toward the tip, at a random angle round it, and is drawn projected (shorter when it points at you), from
    the back ones (darker) to the front ones. `tip_tuft` crowds them forward at the very tip, as a pine's do."""
    length = sum(float(np.linalg.norm(pts[i + 1] - pts[i])) for i in range(len(pts) - 1))
    count = int(length * (1.0 - bare) / (spacing * scale)) + 3
    items = []
    for k in range(count):
        f = bare + (1.0 - bare) * (k + rng.uniform(0, 1)) / count
        p, d = along(pts, f)
        s = np.array([-d[1], d[0]], np.float32)
        at_tip = max(0.0, (f - 0.82) / 0.18) * tip_tuft
        for _ in range(2):
            theta = math.radians(rng.uniform(*elevation)) * (1.0 - 0.6 * at_tip)
            phi = rng.uniform(0, math.tau)
            along_c = math.cos(theta)
            side_c = math.sin(theta) * math.cos(phi)
            depth = math.sin(theta) * math.sin(phi) + depth_bias
            direction = d * along_c + s * side_c
            n_len = needle * scale * rng.uniform(0.8, 1.2) * (0.85 if at_tip > 0.5 else 1.0)
            items.append((depth, p.copy(), direction, n_len, f))
    items.sort(key=lambda i: i[0])
    drawn = twig is None
    for depth, p, direction, n_len, f in items:
        if not drawn and depth > -0.05:
            draw_path(c, pts, twig_r * scale, twig_r * 0.45 * scale, twig * 0.75, twig, 0.45)
            drawn = True
        light = 0.68 + 0.32 * (min(max(depth, -1.0), 1.0) + 1.0) * 0.5
        end = p + direction * n_len
        perp = np.array([-direction[1], direction[0]], np.float32)
        bend = perp * rng.uniform(-curl, curl) * scale
        tip_color = new if (new is not None and f > 0.85) else tip
        c.stroke(p, end, width * scale, 0.42 * scale, jitter(base, rng, 0.12) * light, jitter(tip_color, rng, 0.12) * light,
                 0.38, bend=(float(bend[0]), float(bend[1])), tilt=depth * 0.4)
    if not drawn:
        draw_path(c, pts, twig_r * scale, twig_r * 0.45 * scale, twig * 0.75, twig, 0.45)


def pine_shoot(c: Canvas, rng, start, angle, length, needle=62.0, depth_bias=0.0, scale=1.0, bare=0.12):
    """One Scots pine shoot: a twig carrying paired needles 4-7 cm long, spreading forward all round it and crowded
    into a brush at the tip, with a bud."""
    pts = polyline(start, angle, length, 6, rng.uniform(-0.3, 0.3), rng)
    blue = rng.uniform(0.0, 0.7)
    base = PINE_BASE * (1 - blue) + PINE_BLUE * 0.6 * blue
    tipc = PINE_TIP * (1 - blue * 0.5) + PINE_BLUE * blue * 0.5
    needle_brush(c, rng, pts, needle, (22, 62), base, tipc, scale, spacing=2.4, bare=bare, tip_tuft=0.8,
                 twig=PINE_TWIG, twig_r=2.4, width=1.3, depth_bias=depth_bias, curl=4.0)
    c.dot(pts[-1] + heading(angle) * 3 * scale, 2.6 * scale, PINE_BUD)
    return pts


def pine_spray(c: Canvas, rng):
    """A branchlet: a short twig from the bottom centre fanning into six to eight shoots."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 6.0], np.float32)
    main = polyline(base, rng.uniform(-0.1, 0.1), h * 0.3, 4, rng.uniform(-0.2, 0.2), rng)
    draw_path(c, main, 4.2, 3.0, PINE_TWIG * 0.7, PINE_TWIG * 0.9, 0.5)
    shoots = []
    for k in range(7):
        f = 0.5 + 0.5 * k / 6
        p, d = along(main, f)
        a = math.atan2(d[0], -d[1]) + (k / 6 - 0.5) * 2.2 + rng.uniform(-0.15, 0.15)
        shoots.append((rng.uniform(-1, 1), p, a, h * rng.uniform(0.34, 0.5) * (1.0 - 0.25 * abs(k / 6 - 0.5))))
    shoots.append((0.5, main[-1], math.atan2(*(main[-1] - main[-2]) * np.array([1, -1])), h * 0.55))
    for depth, p, a, length in sorted(shoots, key=lambda t: t[0]):
        pine_shoot(c, rng, p, a, length, depth_bias=depth * 0.3)


def pine_single(c: Canvas, rng):
    """A limb's end: a long leading shoot with side shoots at its last whorl."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 6.0], np.float32)
    lead = polyline(base, rng.uniform(-0.05, 0.05), h * 0.86, 6, rng.uniform(-0.15, 0.15), rng)
    sides = []
    for f, side in ((0.42, -1), (0.46, 1), (0.6, 1), (0.64, -1)):
        p, d = along(lead, f)
        sides.append((p, math.atan2(d[0], -d[1]) + side * math.radians(rng.uniform(30, 50)), h * rng.uniform(0.28, 0.4)))
    for p, a, length in sides[:2]:
        pine_shoot(c, rng, p, a, length, depth_bias=-0.4)
    pine_shoot(c, rng, base, rng.uniform(-0.05, 0.05), h * 0.86, bare=0.25)
    for p, a, length in sides[2:]:
        pine_shoot(c, rng, p, a, length, depth_bias=0.4)


def pine_clump(c: Canvas, rng):
    """A clump of a pine crown seen from the side: shoots fanning up and out from low in the middle, flattish on top,
    dense inside, filling the cell."""
    w, h = c.w, c.h
    centre = np.array([w * 0.5, h * 0.84], np.float32)
    for k in range(48):
        a = rng.uniform(-1.45, 1.45)
        start = centre + np.array([rng.uniform(-90, 90), rng.uniform(-60, 40)], np.float32)
        reach = rng.uniform(0.75, 1.0) * (290 - 70 * math.cos(a))
        pine_shoot(c, rng, start, a, reach, needle=54.0, depth_bias=-0.8 + 1.6 * k / 42, scale=0.9)


def pine_rosette(c: Canvas, rng):
    """A clump seen from above: shoots radiating from its middle, and short ones over the middle so it is full."""
    w, h = c.w, c.h
    centre = np.array([w * 0.5, h * 0.5], np.float32)
    for k in range(34):
        a = rng.uniform(0, math.tau)
        pine_shoot(c, rng, centre + heading(a) * rng.uniform(20, 70), a, rng.uniform(140, 200), needle=54.0,
                   depth_bias=-0.8 + 1.2 * k / 34, scale=0.9)
    for k in range(16):
        a = rng.uniform(0, math.tau)
        pine_shoot(c, rng, centre + heading(a) * rng.uniform(0, 25), a, rng.uniform(60, 110), needle=50.0,
                   depth_bias=0.5, scale=0.9, bare=0.0)


# ---- Norway spruce ----------------------------------------------------------------------------------------------

SPRUCE_BASE = srgb(34, 56, 40)
SPRUCE_TIP = srgb(64, 92, 62)
SPRUCE_NEW = srgb(96, 124, 76)
SPRUCE_TWIG = srgb(98, 72, 52)


def needled_twig(c: Canvas, rng, pts, needle, base, tip, new, twig, scale=1.0, density=1.7, r=2.0, whorl=False):
    """Short stiff needles all round a twig, nearly square to it (a spruce's), or in whorls leaning forward (a
    juniper's)."""
    needle_brush(c, rng, pts, needle, (34, 62) if whorl else (48, 84), base, tip, scale, spacing=density * 1.15,
                 twig=twig, twig_r=r, new=new, width=1.0, curl=1.2)


def frond(c: Canvas, rng, base, angle, length, scale=1.0, colors=None, needle=17.0, droop=0.0, whorl=False):
    """A flat spray: an axis with alternating side twigs, longest near the base, each with a twiglet or two, all
    covered in short needles."""
    base_c, tip_c, new_c, twig_c = colors or (SPRUCE_BASE, SPRUCE_TIP, SPRUCE_NEW, SPRUCE_TWIG)
    axis = polyline(base, angle, length, 8, rng.uniform(-0.2, 0.2) + droop, rng, 0.03)
    twigs = []
    pos = 0.08
    side = rng.choice((-1, 1))
    while pos < 0.92:
        p, d = along(axis, pos)
        a = math.atan2(d[0], -d[1]) + side * math.radians(rng.uniform(42, 64))
        reach = length * (0.12 + 0.36 * (1.0 - pos) ** 1.1) * rng.uniform(0.75, 1.15)
        twigs.append((p, a, reach))
        pos += rng.uniform(0.045, 0.07) * (1.0 if length > 200 else 1.4)
        side = -side
    for p, a, reach in twigs:
        pts = polyline(p, a, reach, 4, rng.uniform(-0.3, 0.3) + droop * 0.5, rng)
        needled_twig(c, rng, pts, needle, base_c, tip_c, new_c, twig_c, scale, whorl=whorl)
        for k in range(int(reach / (45 * scale))):
            q, dq = along(pts, rng.uniform(0.25, 0.7))
            sub = polyline(q, math.atan2(dq[0], -dq[1]) + rng.choice((-1, 1)) * rng.uniform(0.5, 0.9), reach * rng.uniform(0.3, 0.5), 3, 0.0, rng)
            needled_twig(c, rng, sub, needle * 0.9, base_c, tip_c, new_c, twig_c, scale, whorl=whorl)
    needled_twig(c, rng, axis, needle, base_c, tip_c, new_c, twig_c, scale, r=3.0, whorl=whorl)


def spruce_frond(c: Canvas, rng):
    frond(c, rng, np.array([c.w * 0.5, c.h - 6.0], np.float32), rng.uniform(-0.06, 0.06), c.h * 0.9)


def spruce_curtain(c: Canvas, rng):
    """A branch across the top of the cell with twigs hanging from it (the comb form of a Norway spruce)."""
    w, h = c.w, c.h
    branch = polyline(np.array([8.0, 40.0], np.float32), math.radians(92), w - 16, 8, math.radians(6), rng, 0.02)
    hangers = []
    for k in range(20):
        f = (k + rng.uniform(0.1, 0.9)) / 20
        p, _ = along(branch, f)
        hangers.append((p, math.radians(180 + rng.uniform(-14, 14)), rng.uniform(0.45, 0.88) * (h - 50)))
    for p, a, reach in hangers:
        pts = polyline(p, a, reach, 6, rng.uniform(-0.25, 0.25), rng, 0.05)
        needled_twig(c, rng, pts, 15.0, SPRUCE_BASE, SPRUCE_TIP, SPRUCE_NEW, SPRUCE_TWIG, 1.0, r=1.8)
        if reach > 200:
            q, dq = along(pts, rng.uniform(0.3, 0.55))
            sub = polyline(q, math.atan2(dq[0], -dq[1]) + rng.choice((-1, 1)) * 0.5, reach * 0.35, 3, 0.0, rng)
            needled_twig(c, rng, sub, 13.0, SPRUCE_BASE, SPRUCE_TIP, SPRUCE_NEW, SPRUCE_TWIG, 1.0, r=1.5)
    needled_twig(c, rng, branch, 18.0, SPRUCE_BASE, SPRUCE_TIP, SPRUCE_TIP, SPRUCE_TWIG, 1.0, r=4.0)


def spruce_clump(c: Canvas, rng):
    """Fronds stacked into a dense clump, for the cards that stand for a whole branch further away."""
    w, h = c.w, c.h
    for k in range(10):
        a = rng.uniform(-1.0, 1.0)
        base = np.array([w * 0.5 + rng.uniform(-50, 50), h - 10 - rng.uniform(0, 60)], np.float32)
        frond(c, rng, base, a, h * rng.uniform(0.5, 0.82) * (1.0 - 0.25 * abs(a)), scale=0.85, needle=15.0)


def spruce_rosette(c: Canvas, rng):
    """A tier of a spruce seen from above: fronds radiating from the middle."""
    w, h = c.w, c.h
    centre = np.array([w * 0.5, h * 0.5], np.float32)
    for k in range(14):
        a = k / 14 * math.tau + rng.uniform(-0.2, 0.2)
        frond(c, rng, centre + heading(a) * rng.uniform(0, 25), a, rng.uniform(170, 235), scale=0.85, needle=15.0)


# ---- ground plants ----------------------------------------------------------------------------------------------

# Olive-bronze foliage (research/materials_vegetation.md 5.4: a heather cushion reads olive-bronze, not magenta); the
# flowers of late September, mostly gone over to a dull mauve-brown.
HEATHER_LEAF = srgb(70, 82, 46)
HEATHER_LEAF_TIP = srgb(112, 104, 62)
HEATHER_STEM = srgb(92, 66, 46)
HEATHER_FLOWERS = (srgb(150, 100, 134), srgb(128, 88, 116), srgb(164, 122, 150), srgb(116, 84, 104))


def heather(c: Canvas, rng, stems=6, flowers=0.45, faded=0.15):
    """Calluna: wiry stems fanning from the base, clothed in tiny scale leaves, flower spikes on their upper part."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 4.0], np.float32)
    for s in range(stems):
        a = rng.uniform(-0.22, 0.22)
        pts = polyline(base + np.array([rng.uniform(-24, 24), 0], np.float32), a, h * rng.uniform(0.6, 0.92), 7,
                       rng.uniform(-0.15, 0.15), rng, 0.04)
        draw_path(c, pts, 2.6, 1.2, HEATHER_STEM * 0.7, HEATHER_STEM, 0.4)
        branches = [pts]
        for k in range(rng.integers(3, 6)):
            p, d = along(pts, rng.uniform(0.25, 0.85))
            side = rng.choice((-1, 1))
            branches.append(polyline(p, math.atan2(d[0], -d[1]) + side * rng.uniform(0.25, 0.5), h * rng.uniform(0.1, 0.22), 3,
                                     -side * 0.3, rng))
        for b in branches:
            draw_path(c, b, 1.6, 0.8, HEATHER_STEM * 0.8, HEATHER_STEM, 0.4)
            length = sum(float(np.linalg.norm(b[i + 1] - b[i])) for i in range(len(b) - 1))
            for k in range(int(length / 2.2)):
                f = k / max(length / 2.2, 1)
                p, d = along(b, f)
                for side in (-1, 1):
                    a2 = math.atan2(d[0], -d[1]) + side * math.radians(rng.uniform(25, 60))
                    c.stroke(p, p + heading(a2) * rng.uniform(4, 8), 1.4, 0.6, jitter(HEATHER_LEAF, rng, 0.15),
                             jitter(HEATHER_LEAF_TIP, rng, 0.15), 0.3)
            # Flowers on the upper part of each stem.
            for k in range(int(length * flowers / 1.7)):
                f = 1.0 - rng.uniform(0, flowers) ** 1.3
                p, d = along(b, f)
                off = heading(math.atan2(d[0], -d[1]) + math.pi / 2) * rng.uniform(-4.5, 4.5)
                color = HEATHER_FLOWERS[rng.integers(0, 4)]
                if rng.uniform() < faded:
                    color = color * 0.6 + srgb(120, 96, 80) * 0.4
                c.dot(p + off, rng.uniform(2.4, 3.6), jitter(color, rng, 0.1))


CROWBERRY_LEAF = srgb(44, 66, 38)
CROWBERRY_TIP = srgb(78, 102, 54)
CROWBERRY_STEM = srgb(128, 70, 50)


def crowberry(c: Canvas, rng):
    """Empetrum: sprawling red-brown stems thick with short needle-like leaves, a few black berries."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 4.0], np.float32)
    for s in range(16):
        a = rng.uniform(-0.45, 0.45)
        pts = polyline(base + np.array([rng.uniform(-40, 40), 0], np.float32), a, h * rng.uniform(0.35, 0.9), 6,
                       rng.uniform(-0.4, 0.4), rng, 0.08)
        needled_twig(c, rng, pts, 11.0, CROWBERRY_LEAF, CROWBERRY_TIP, CROWBERRY_TIP, CROWBERRY_STEM, 1.0, density=2.0, r=1.8)
        for k in range(2):
            q, dq = along(pts, rng.uniform(0.3, 0.7))
            sub = polyline(q, math.atan2(dq[0], -dq[1]) + rng.choice((-1, 1)) * 0.6, h * rng.uniform(0.12, 0.25), 3, 0.0, rng)
            needled_twig(c, rng, sub, 10.0, CROWBERRY_LEAF, CROWBERRY_TIP, CROWBERRY_TIP, CROWBERRY_STEM, 1.0, density=2.0, r=1.4)
        for k in range(rng.integers(0, 3)):
            p, _ = along(pts, rng.uniform(0.3, 0.9))
            c.dot(p + rng.uniform(-6, 6, 2).astype(np.float32), 3.8, srgb(24, 22, 30), shade=0.6)


FERN_DARK = srgb(50, 82, 32)
FERN_LIGHT = srgb(94, 122, 48)
FERN_BROWN = srgb(138, 108, 58)


def fern(c: Canvas, rng):
    """A fern frond: a curved rachis with alternating pinnae, each fringed with pinnules, longest low down."""
    w, h = c.w, c.h
    rachis = polyline(np.array([w * 0.5, h - 4.0], np.float32), rng.uniform(-0.05, 0.05), h * 0.95, 10,
                      rng.uniform(-0.3, 0.3), rng, 0.02)
    draw_path(c, rachis, 2.4, 0.8, srgb(96, 112, 52), srgb(110, 130, 60), 0.4)
    brown = rng.uniform(0, 0.25)
    pos = 0.12
    side = 1
    while pos < 0.97:
        p, d = along(rachis, pos)
        profile = math.sin(math.pi * min(1.0, (pos - 0.05) / 0.95)) ** 0.7
        reach = (w * 0.47) * profile * (1.0 - 0.35 * pos) + 6
        a = math.atan2(d[0], -d[1]) + side * math.radians(rng.uniform(55, 72))
        pinna = polyline(p, a, reach, 4, -side * 0.25, rng, 0.02)
        draw_path(c, pinna, 1.4, 0.5, FERN_DARK, FERN_LIGHT, 0.3)
        n = max(int(reach / 4.0), 2)
        for k in range(n):
            f = k / n
            q, dq = along(pinna, f)
            size = (1.0 - f) * 9.0 + 3.0
            for s2 in (-1, 1):
                a2 = math.atan2(dq[0], -dq[1]) + s2 * math.radians(62)
                col = FERN_DARK * (1 - f) + FERN_LIGHT * f
                if rng.uniform() < brown:
                    col = col * 0.5 + FERN_BROWN * 0.5
                c.stroke(q, q + heading(a2) * size, 2.4, 1.2, jitter(col, rng, 0.08), jitter(col * 1.1, rng, 0.08), 0.25)
        pos += 0.045
        side = -side


GRASS_GREEN = (srgb(92, 116, 56), srgb(124, 138, 70), srgb(78, 100, 50))
GRASS_STRAW = (srgb(172, 160, 112), srgb(150, 138, 92), srgb(190, 176, 128))


def grass(c: Canvas, rng, dry=0.25, blades=56):
    w, h = c.w, c.h
    for k in range(blades):
        straw = rng.uniform() < dry
        palette = GRASS_STRAW if straw else GRASS_GREEN
        col = palette[rng.integers(0, 3)]
        base = np.array([w * 0.5 + rng.uniform(-28, 28), h - 2.0], np.float32)
        length = h * rng.uniform(0.45, 0.94)
        # Lean no further than keeps the tip inside the cell.
        room = (w * 0.5 - 10 - abs(base[0] - w * 0.5)) / length
        a = float(np.clip(rng.normal(0.0, 0.22), -room * 0.75, room * 0.75))
        pts = polyline(base, a, length, 6, a * rng.uniform(0.2, 0.6), rng, 0.01)
        draw_path(c, pts, rng.uniform(2.2, 3.2), 0.35, jitter(col * 0.6, rng), jitter(col, rng), 0.22)
        if straw and rng.uniform() < 0.25:
            for j in range(10):
                p, d = along(pts, 0.86 + j * 0.013)
                c.dot(p + heading(math.atan2(d[0], -d[1]) + rng.choice((-1, 1)) * 1.2) * 2.5, 1.8, jitter(col * 0.85, rng))


JUNIPER = (srgb(56, 78, 66), srgb(98, 120, 104), srgb(120, 140, 120), srgb(92, 68, 50))


def juniper(c: Canvas, rng):
    frond(c, rng, np.array([c.w * 0.5, c.h - 6.0], np.float32), rng.uniform(-0.05, 0.05), c.h * 0.88, scale=0.8,
          colors=JUNIPER, needle=16.0, whorl=True)


def moss(c: Canvas, rng):
    """An opaque cushion of moss: soft lumps of green and gold with darker hollows, and a fuzz of tiny stems."""
    w, h = c.w, c.h
    field = np.zeros((h, w), np.float32)
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    for k in range(40):
        f = rng.uniform(0.01, 0.12)
        a = rng.uniform(0, math.tau)
        field += math.sqrt(0.02 / f) * np.sin((xs * math.cos(a) + ys * math.sin(a)) * f + rng.uniform(0, math.tau))
    field = (field - field.min()) / (field.max() - field.min())
    # Dull olive and grey-green (a wet bog moss under overcast, not lawn green), with grey lichen flecks.
    dark, mid, light = srgb(44, 52, 32), srgb(80, 90, 56), srgb(120, 124, 86)
    t = field[..., None]
    rgb = np.where(t < 0.5, dark + (mid - dark) * (t / 0.5), mid + (light - mid) * ((t - 0.5) / 0.5))
    fleck = np.zeros((h, w), np.float32)
    for k in range(18):
        f = rng.uniform(0.15, 0.35)
        a = rng.uniform(0, math.tau)
        fleck += np.sin((xs * math.cos(a) + ys * math.sin(a)) * f + rng.uniform(0, math.tau))
    fleck = np.clip((fleck - 2.6) / 1.5, 0.0, 1.0)[..., None]
    rgb = rgb * (1 - fleck * 0.6) + srgb(150, 152, 138) * fleck * 0.6
    gy, gx = np.gradient(field * 6.0)
    nrm = np.stack([-gx, gy, np.ones_like(gx)], axis=-1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    c.fill(rgb.astype(np.float32), nrm.astype(np.float32))
    for k in range(2400):
        p = np.array([rng.uniform(0, w), rng.uniform(0, h)], np.float32)
        a = rng.uniform(0, math.tau)
        col = jitter(light if rng.uniform() < 0.5 else mid, rng, 0.15)
        c.stroke(p, p + heading(a) * rng.uniform(3, 7), 0.9, 0.4, col * 0.8, col, 0.3)


# ---- the ground: needle litter and lichen, seen from above (the ground atlas; a cell is about 0.7 m across) ------

def patch_mask(w: int, h: int, rng, radius: float = 0.78, lobes: float = 0.22) -> np.ndarray:
    """An irregular patch, 1 inside and 0 outside with a ragged soft edge: a lobed outline round the cell's middle."""
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    x = (xs + 0.5) / w * 2.0 - 1.0
    y = (ys + 0.5) / h * 2.0 - 1.0
    r = np.sqrt(x * x + y * y)
    a = np.arctan2(y, x)
    outline = np.ones_like(r)
    for k, amount in ((2, 1.0), (3, 0.7), (5, 0.45), (8, 0.25)):
        outline += lobes * amount * np.sin(k * a + rng.uniform(0, math.tau)) / 1.6
    wobble = np.zeros_like(r)
    for k in range(10):
        f = rng.uniform(4.0, 14.0)
        b = rng.uniform(0, math.tau)
        wobble += np.sin((x * math.cos(b) + y * math.sin(b)) * f + rng.uniform(0, math.tau)) * 0.025
    return np.clip((radius * outline - r + wobble) / 0.14, 0.0, 1.0)


def scatter_points(mask: np.ndarray, rng, count: int, power: float = 1.0):
    """`count` points accepted by the mask (more where it is 1)."""
    h, w = mask.shape
    points = []
    tries = 0
    while len(points) < count and tries < count * 20:
        tries += 1
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        if rng.uniform() < mask[int(y), int(x)] ** power:
            points.append(np.array([x, y], np.float32))
    return points


LITTER_COLORS = (srgb(138, 88, 54), srgb(120, 82, 56), srgb(156, 102, 62), srgb(112, 100, 86), srgb(94, 82, 70),
                 srgb(72, 58, 46), srgb(146, 138, 124))
LITTER_WEIGHTS = (0.24, 0.2, 0.08, 0.18, 0.12, 0.12, 0.06)


def cone(c: Canvas, rng, at, angle, length, width, body, tip):
    """A fallen cone lying on its side: a soft shadow under it, then rows of scales from its base to its tip."""
    d = heading(angle)
    s = np.array([-d[1], d[0]], np.float32)
    c.dot(at + np.array([3.0, 4.0], np.float32), width * 0.6, srgb(40, 30, 22), shade=0.0, opacity=0.45)
    rows = max(int(length / (width * 0.2)), 5)
    for i in range(rows):
        t = (i + 0.5) / rows
        centre = at + d * (length * (t - 0.5))
        half = width * 0.5 * math.sin(math.pi * min(1.0, 0.08 + t * 0.92)) ** 0.7
        n = max(int(half / 3.5), 2)
        for j in range(-n, n + 1):
            off = (j + (0.5 if i % 2 else 0.0)) / (n + 0.5)
            p = centre + s * (half * off)
            col = jitter(body * (0.8 + 0.25 * (1 - abs(off))), rng, 0.08)
            c.stroke(p - d * (width * 0.07), p + d * (width * 0.11), width * 0.12, width * 0.08, col * 0.7,
                     jitter(tip, rng, 0.08), 0.45)


def litter(c: Canvas, rng, needle: float, spruce: bool):
    """Fallen needles over dark duff, rusty and grey-brown, darker where they are older, a twig or two and a few
    cones lying on top."""
    w, h = c.w, c.h
    mask = patch_mask(w, h, rng)
    # Duff under it all, so the middle is solid.
    for p in scatter_points(mask, rng, 1500, 3.0):
        c.dot(p, rng.uniform(3.0, 8.0), jitter(srgb(58, 45, 34), rng, 0.15), shade=0.2)
    weights = np.array(LITTER_WEIGHTS) / sum(LITTER_WEIGHTS)

    def needles(count, bright):
        for p in scatter_points(mask, rng, count, 1.2):
            col = LITTER_COLORS[rng.choice(len(LITTER_COLORS), p=weights)] * bright
            a = rng.uniform(0, math.tau)
            length = needle * rng.uniform(0.7, 1.2)
            bend = heading(a + math.pi / 2) * rng.uniform(-2.0, 2.0)
            c.stroke(p, p + heading(a) * length, 1.25 if not spruce else 1.1, 0.6, jitter(col, rng, 0.1),
                     jitter(col * 1.06, rng, 0.1), 0.35, bend=(float(bend[0]), float(bend[1])))
            if not spruce and rng.uniform() < 0.45:
                # A pine's needles fall in pairs.
                b = a + rng.choice((-1, 1)) * rng.uniform(0.15, 0.4)
                c.stroke(p, p + heading(b) * length * rng.uniform(0.9, 1.05), 1.2, 0.6, jitter(col, rng, 0.1),
                         jitter(col * 1.06, rng, 0.1), 0.35)

    # Old needles below, darker and greyer; newer ones over them.
    needles(2600, 0.72)
    needles(2400, 0.88)
    # Twigs lying across it, from near its middle.
    for k in range(rng.integers(1, 3)):
        start = scatter_points(mask, rng, 1, 4.0)[0]
        a = rng.uniform(0, math.tau)
        pts = polyline(start, a, rng.uniform(100, 190), 5, rng.uniform(-0.5, 0.5), rng, 0.08)
        draw_path(c, pts, 3.4, 1.5, srgb(92, 78, 64), srgb(116, 100, 84), 0.5)
        for j in range(rng.integers(2, 4)):
            q, dq = along(pts, rng.uniform(0.2, 0.8))
            side = polyline(q, math.atan2(dq[0], -dq[1]) + rng.choice((-1, 1)) * rng.uniform(0.5, 1.0), rng.uniform(20, 45), 2,
                            0.0, rng)
            draw_path(c, side, 1.7, 0.9, srgb(96, 82, 68), srgb(118, 102, 86), 0.5)
    # Cones on top, well inside the patch.
    for at in scatter_points(mask, rng, int(rng.integers(2, 5)), 6.0):
        if spruce:
            cone(c, rng, at, rng.uniform(0, math.tau), rng.uniform(80, 100), rng.uniform(25, 30),
                 srgb(132, 92, 58), srgb(164, 122, 82))
        else:
            cone(c, rng, at, rng.uniform(0, math.tau), rng.uniform(38, 48), rng.uniform(24, 28),
                 srgb(104, 78, 56), srgb(142, 114, 86))
    # A few needles fallen since.
    needles(350, 1.0)


LICHEN_PALE = (srgb(188, 194, 172), srgb(166, 176, 150), srgb(206, 210, 192), srgb(150, 164, 132))


def lichen_reindeer(c: Canvas, rng):
    """Reindeer lichen (Cladonia): pale sage cushions of fine branches, packed with dark gaps between."""
    w, h = c.w, c.h
    mask = patch_mask(w, h, rng, radius=0.74, lobes=0.3)
    for p in scatter_points(mask, rng, 900, 1.5):
        c.dot(p, rng.uniform(4.0, 9.0), jitter(srgb(96, 102, 86), rng, 0.12), shade=0.3)
    for centre in scatter_points(mask, rng, 120, 1.2):
        radius = rng.uniform(16, 42)
        c.dot(centre + np.array([2.0, 3.0], np.float32), radius * 0.95, srgb(70, 74, 62), shade=0.0, opacity=0.6)
        for k in range(int(radius * 9)):
            q = centre + heading(rng.uniform(0, math.tau)) * radius * math.sqrt(rng.uniform(0, 1))
            light = 0.8 + 0.25 * float(np.clip(-(q - centre) @ np.array([0.6, 0.8], np.float32) / radius, -1, 1))
            col = LICHEN_PALE[rng.integers(0, 4)] * light
            a = rng.uniform(0, math.tau)
            c.stroke(q, q + heading(a) * rng.uniform(3, 8), 1.3, 0.7, jitter(col * 0.85, rng, 0.06), jitter(col, rng, 0.06), 0.35)
            if rng.uniform() < 0.25:
                c.dot(q, 1.4, jitter(col * 1.05, rng, 0.05), shade=0.3)


def lichen_rosettes(c: Canvas, rng):
    """Crusts and rosettes on bare rock: a pale grey and grey-green crust, leafy grey-green rosettes of forking lobes
    (lopsided, overlapping, paler at their rims) with a few dark fruits, yellow-green map lichen in islands of tiles
    with thin black lines between, and a little orange."""
    w, h = c.w, c.h
    mask = patch_mask(w, h, rng, radius=0.72, lobes=0.34)
    crust = (srgb(160, 162, 150), srgb(146, 152, 134), srgb(172, 172, 162), srgb(136, 140, 128))
    for p in scatter_points(mask, rng, 1800, 1.3):
        c.dot(p, rng.uniform(3.0, 7.0), jitter(crust[rng.integers(0, 4)], rng, 0.08), shade=0.08)
    # Map lichen: an irregular black blot, tiled over in yellow-green, the black showing as thin lines between.
    for centre in scatter_points(mask, rng, 18, 1.8):
        blobs = [(centre + heading(rng.uniform(0, math.tau)) * rng.uniform(0, 14), rng.uniform(8, 18))
                 for _ in range(rng.integers(2, 5))]
        for at, r in blobs:
            c.dot(at, r, srgb(36, 36, 32), shade=0.0)
        for at, r in blobs:
            step = 6.0
            for gy in np.arange(-r, r, step):
                for gx in np.arange(-r, r, step):
                    q = at + np.array([gx + rng.uniform(-1.2, 1.2), gy + rng.uniform(-1.2, 1.2)], np.float32)
                    if np.linalg.norm(q - at) < r - 1.5:
                        col = srgb(164, 172, 84) if rng.uniform() < 0.7 else srgb(146, 156, 74)
                        c.dot(q, rng.uniform(2.8, 3.4), jitter(col, rng, 0.08), shade=0.35)
    # A few small orange crusts (Xanthoria), as on rock near the sea.
    for centre in scatter_points(mask, rng, 7, 2.0):
        for k in range(rng.integers(6, 14)):
            c.dot(centre + heading(rng.uniform(0, math.tau)) * rng.uniform(0, 9), rng.uniform(1.8, 3.2),
                  jitter(srgb(178, 116, 56), rng, 0.1), shade=0.35)
    # Leafy rosettes: lopsided (lobes of uneven reach, some missing), forking at their ends, paler at the rims.
    for centre in scatter_points(mask, rng, 15, 1.6):
        radius = rng.uniform(18, 44)
        tone = rng.uniform(0.9, 1.08)
        skew = rng.uniform(0, math.tau)
        lobes = int(radius * 0.4) + 4
        for k in range(lobes):
            if rng.uniform() < 0.2:
                continue
            a = k / lobes * math.tau + rng.uniform(-0.3, 0.3)
            reach = radius * rng.uniform(0.4, 0.62) * (0.7 + 0.3 * math.cos(a - skew))
            pts = polyline(centre + heading(a) * radius * rng.uniform(0.05, 0.2), a, reach, 3, rng.uniform(-0.6, 0.6), rng, 0.2)
            draw_path(c, pts, rng.uniform(2.4, 3.4), rng.uniform(3.6, 4.6), jitter(srgb(116, 126, 104) * tone, rng, 0.08),
                      jitter(srgb(152, 162, 136) * tone, rng, 0.08), 0.4)
            for side in (-1, 1):
                if rng.uniform() < 0.3:
                    continue
                q, dq = along(pts, rng.uniform(0.75, 0.95))
                tip = polyline(q, math.atan2(dq[0], -dq[1]) + side * rng.uniform(0.2, 0.6), reach * rng.uniform(0.35, 0.6),
                               2, side * 0.3, rng, 0.15)
                draw_path(c, tip, 3.4, rng.uniform(4.0, 5.4), jitter(srgb(146, 156, 130) * tone, rng, 0.08),
                          jitter(srgb(180, 188, 166) * tone, rng, 0.08), 0.4)
        for k in range(rng.integers(0, int(radius / 9) + 1)):
            q = centre + heading(rng.uniform(0, math.tau)) * radius * 0.3 * math.sqrt(rng.uniform(0, 1))
            c.dot(q, rng.uniform(1.8, 3.0), jitter(srgb(78, 60, 46), rng, 0.15), shade=0.5)


# ---- silver and downy birch -------------------------------------------------------------------------------------
# Small leaves (3 to 6 cm, ovate to triangular, pointed) alternate along thin dark twigs that hang from the limbs:
# a lighter, finer, more open canopy than the pines', yellow-green over a paler underside, a few leaves already
# turning. The same four cells as the pine atlas (a spray, a long hanging shoot, a clump seen from the side with its
# foliage in the lower 78%, a rosette seen from above), so the trees reuse the pine's card layouts.

BIRCH_DARK = srgb(78, 104, 46)
BIRCH_LIGHT = srgb(136, 158, 74)
BIRCH_UNDER = srgb(150, 162, 118)
BIRCH_TURNING = srgb(184, 166, 70)
BIRCH_TWIG = srgb(72, 48, 38)


def birch_leaf(c: Canvas, rng, p, angle, size, depth):
    """One leaf from its stalk's end at p, `angle` from up, `size` pixels long: a short stalk, then a blade widest a
    third of the way along, tapering to a point, lit by how it faces (depth -1 back .. 1 front), some showing their
    paler undersides and a few turning yellow."""
    d = heading(angle)
    stalk = p + d * size * 0.22
    widest = stalk + d * size * 0.3
    tip = stalk + d * size * 0.78
    roll = rng.uniform(0, 1)
    if roll < 0.04:
        color = BIRCH_TURNING
    elif roll < 0.22:
        color = BIRCH_UNDER
    else:
        color = BIRCH_DARK * (1 - rng.uniform(0.15, 0.9)) + BIRCH_LIGHT * rng.uniform(0.15, 0.9)
    light = 0.66 + 0.34 * (min(max(depth, -1.0), 1.0) + 1.0) * 0.5
    color = jitter(color, rng, 0.1, 0.03) * light
    c.stroke(p, stalk, 0.9, 0.7, BIRCH_TWIG * light, BIRCH_TWIG * light, 0.3)
    width = size * rng.uniform(0.26, 0.34)
    tilt = depth * 0.5 + rng.uniform(-0.25, 0.25)
    c.stroke(stalk, widest, width * 0.35, width, color * 0.94, color, 0.3, tilt=tilt)
    c.stroke(widest, tip, width, 0.6, color, color * 1.04, 0.3, tilt=tilt)
    # The midrib, faintly lighter.
    c.stroke(stalk, tip - d * size * 0.08, 0.6, 0.35, color * 1.12, color * 1.08, 0.0, opacity=0.5)


def birch_twig(c: Canvas, rng, start, angle, length, leaf=34.0, curl=0.0, depth_bias=0.0, spacing=0.42, r=1.3):
    """A thin twig from `start`, `angle` from up, curving by `curl`, with leaves alternating along it on short shoots,
    angled forward, the back ones drawn first, darker."""
    pts = polyline(start, angle, length, 6, curl, rng, wobble=0.06)
    total = sum(float(np.linalg.norm(pts[i + 1] - pts[i])) for i in range(len(pts) - 1))
    count = max(2, int(total / (leaf * spacing)))
    items = []
    side = 1.0 if rng.random() < 0.5 else -1.0
    for k in range(count):
        f = 0.12 + 0.88 * (k + rng.uniform(0.1, 0.9)) / count
        p, d = along(pts, f)
        a = math.atan2(d[0], -d[1]) + side * math.radians(rng.uniform(30, 75))
        depth = rng.uniform(-1, 1) + depth_bias
        items.append((depth, p, a, leaf * rng.uniform(0.75, 1.2) * (0.8 + 0.2 * f)))
        side = -side
    # The last leaves at the tip, pointing on along it.
    p, d = along(pts, 0.999)
    items.append((depth_bias + 0.3, p, math.atan2(d[0], -d[1]) + rng.uniform(-0.3, 0.3), leaf * 0.85))
    items.sort(key=lambda i: i[0])
    drawn = False
    for depth, p, a, size in items:
        if not drawn and depth > -0.1:
            draw_path(c, pts, r, r * 0.5, BIRCH_TWIG * 0.8, BIRCH_TWIG, 0.4)
            drawn = True
        birch_leaf(c, rng, p, a, size, depth)
    if not drawn:
        draw_path(c, pts, r, r * 0.5, BIRCH_TWIG * 0.8, BIRCH_TWIG, 0.4)
    return pts


def birch_spray(c: Canvas, rng):
    """A branchlet: a twig from the bottom centre, fanning into five to seven leafy twigs that curve over."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 6.0], np.float32)
    main = polyline(base, rng.uniform(-0.1, 0.1), h * 0.5, 5, rng.uniform(-0.2, 0.2), rng)
    draw_path(c, main, 2.4, 1.4, BIRCH_TWIG * 0.7, BIRCH_TWIG, 0.45)
    twigs = []
    for k in range(9):
        f = 0.15 + 0.85 * k / 8
        p, d = along(main, f)
        side = -1 if k % 2 else 1
        a = math.atan2(d[0], -d[1]) + side * rng.uniform(0.4, 1.1)
        twigs.append((rng.uniform(-1, 1), p, a, h * rng.uniform(0.3, 0.46) * (1.1 - 0.4 * f), side))
    for depth, p, a, length, side in sorted(twigs, key=lambda t: t[0]):
        birch_twig(c, rng, p, a, length, leaf=36.0, curl=side * rng.uniform(0.2, 0.7), depth_bias=depth * 0.3)
    birch_twig(c, rng, main[-1], rng.uniform(-0.2, 0.2), h * 0.36, depth_bias=0.4)


def birch_shoot(c: Canvas, rng):
    """A long, thin hanging shoot (the trees hang it from a limb): leaves all along it, with two or three side
    shoots."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 6.0], np.float32)
    lead = polyline(base, rng.uniform(-0.05, 0.05), h * 0.9, 8, rng.uniform(-0.25, 0.25), rng, wobble=0.05)
    for f in (0.35, 0.55, 0.72):
        p, d = along(lead, f)
        side = rng.choice((-1, 1))
        birch_twig(c, rng, p, math.atan2(d[0], -d[1]) + side * rng.uniform(0.35, 0.6), h * rng.uniform(0.22, 0.32),
                   leaf=30.0, curl=-side * 0.4, depth_bias=rng.uniform(-0.6, 0.2))
    birch_twig(c, rng, base, math.atan2(*(lead[1] - lead[0]) * np.array([1, -1])), h * 0.9, leaf=32.0,
               curl=rng.uniform(-0.25, 0.25), depth_bias=0.2, spacing=0.5)


def birch_clump(c: Canvas, rng):
    """A mass of the crown seen from the side: leafy twigs fanning up and out from low in the middle and drooping at
    their ends, open, with sky through it; its foliage in the lower 78% of the cell, as the pine's clump."""
    w, h = c.w, c.h
    centre = np.array([w * 0.5, h * 0.84], np.float32)
    for k in range(56):
        a = rng.uniform(-1.35, 1.35)
        start = centre + np.array([rng.uniform(-90, 90), rng.uniform(-60, 30)], np.float32)
        reach = rng.uniform(0.65, 1.0) * (310 - 80 * math.cos(a))
        birch_twig(c, rng, start, a, reach, leaf=32.0, curl=math.copysign(rng.uniform(0.15, 0.6), a),
                   depth_bias=-0.8 + 1.6 * k / 56, spacing=0.5)


def birch_rosette(c: Canvas, rng):
    """A mass seen from above: leafy twigs radiating from its middle, and short ones over the middle."""
    w, h = c.w, c.h
    centre = np.array([w * 0.5, h * 0.5], np.float32)
    for k in range(40):
        a = rng.uniform(0, math.tau)
        birch_twig(c, rng, centre + heading(a) * rng.uniform(15, 60), a, rng.uniform(130, 200), leaf=32.0,
                   curl=rng.uniform(-0.6, 0.6), depth_bias=-0.8 + 1.2 * k / 40, spacing=0.5)
    for k in range(18):
        a = rng.uniform(0, math.tau)
        birch_twig(c, rng, centre + heading(a) * rng.uniform(0, 20), a, rng.uniform(50, 100), leaf=30.0,
                   depth_bias=0.5, spacing=0.45)

# ---- dwarf shrubs of the forest floor and heath (DECISIONS 109) -------------------------------------------------

BILBERRY_LEAF = (srgb(84, 120, 50), srgb(110, 146, 62), srgb(70, 104, 44))
BILBERRY_STEM = srgb(72, 108, 52)
BILBERRY_BERRY = srgb(44, 48, 76)
LINGON_LEAF = (srgb(34, 58, 30), srgb(48, 76, 38), srgb(28, 50, 28))
LINGON_STEM = srgb(96, 70, 50)
LINGON_BERRY = srgb(168, 30, 32)


def shrub_leaf(c: Canvas, rng, p, angle, size, depth, color, stalk_color, round_tip=False, gloss=0.0):
    """A small entire leaf from its stalk at p: a blade widest near its middle (round-tipped for lingonberry), lit by
    how it faces, a pale midrib, and on glossy leaves (lingonberry) a highlight along one side."""
    d = heading(angle)
    stalk = p + d * size * 0.12
    widest = stalk + d * size * 0.42
    tip = stalk + d * size * (0.86 if round_tip else 0.9)
    light = 0.66 + 0.34 * (min(max(depth, -1.0), 1.0) + 1.0) * 0.5
    col = jitter(color, rng, 0.1, 0.03) * light
    c.stroke(p, stalk, 0.8, 0.7, stalk_color * light, stalk_color * light, 0.3)
    width = size * rng.uniform(0.42, 0.5) * (1.15 if round_tip else 1.0)
    tilt = depth * 0.5 + rng.uniform(-0.25, 0.25)
    c.stroke(stalk, widest, width * 0.4, width, col * 0.95, col, 0.3, tilt=tilt)
    c.stroke(widest, tip, width, width * (0.55 if round_tip else 0.25), col, col * 1.03, 0.3, tilt=tilt)
    c.stroke(stalk, tip - d * size * 0.1, 0.5, 0.3, col * 1.15, col * 1.1, 0.0, opacity=0.45)
    if gloss > 0.0:
        side = np.array([-d[1], d[0]], np.float32) * width * 0.25
        c.stroke(stalk + d * size * 0.15 + side, widest + side, 0.9, 0.7, col * (1.0 + gloss), col * (1.0 + gloss), 0.0,
                 opacity=0.6)


def vaccinium(c: Canvas, rng, kind: str):
    """Bilberry (Vaccinium myrtillus): green, angular stems branching zigzag from the base, light green pointed leaves
    alternating along them, a few blue-black berries. Lingonberry (V. vitis-idaea): low woody stems crowded with
    glossy, dark, round-tipped leaves and clusters of red berries at their tips."""
    w, h = c.w, c.h
    base = np.array([w * 0.5, h - 4.0], np.float32)
    bil = kind == "bilberry"
    stems = 7 if bil else 9
    items = []
    for s in range(stems):
        a = rng.uniform(-0.35, 0.35) if bil else rng.uniform(-0.4, 0.4)
        length = h * (rng.uniform(0.55, 0.92) if bil else rng.uniform(0.35, 0.7))
        pts = polyline(base + np.array([rng.uniform(-30, 30), 0], np.float32), a, length, 7,
                       rng.uniform(-0.3, 0.3), rng, 0.09 if bil else 0.05)
        branches = [pts]
        for k in range(rng.integers(2, 5)):
            p, d = along(pts, rng.uniform(0.3, 0.8))
            side = rng.choice((-1, 1))
            branches.append(polyline(p, math.atan2(d[0], -d[1]) + side * rng.uniform(0.4, 0.8), h * rng.uniform(0.14, 0.3), 4,
                                     -side * 0.2, rng, 0.08 if bil else 0.04))
        for b in branches:
            items.append((rng.uniform(-1, 1), b))
    for depth, b in sorted(items, key=lambda t: t[0]):
        draw_path(c, b, 2.2 if bil else 2.0, 1.0, (BILBERRY_STEM if bil else LINGON_STEM) * 0.8,
                  BILBERRY_STEM if bil else LINGON_STEM, 0.4)
        length = sum(float(np.linalg.norm(b[i + 1] - b[i])) for i in range(len(b) - 1))
        spacing = 15.0 if bil else 8.0
        side = 1
        for k in range(int(length / spacing)):
            f = 0.15 + 0.85 * (k + rng.uniform(0, 0.6)) / max(length / spacing, 1)
            p, d = along(b, min(f, 0.99))
            a = math.atan2(d[0], -d[1]) + side * math.radians(rng.uniform(35, 70))
            palette = BILBERRY_LEAF if bil else LINGON_LEAF
            size = rng.uniform(15, 21) if bil else rng.uniform(11, 15)
            shrub_leaf(c, rng, p, a, size, depth + rng.uniform(-0.5, 0.5), palette[rng.integers(0, 3)],
                       BILBERRY_STEM if bil else LINGON_STEM, round_tip=not bil, gloss=0.0 if bil else 0.35)
            side = -side
        if bil:
            for k in range(rng.integers(0, 2) + (1 if rng.uniform() < 0.5 else 0)):
                p, _ = along(b, rng.uniform(0.3, 0.8))
                c.dot(p + rng.uniform(-5, 5, 2).astype(np.float32), 4.2, BILBERRY_BERRY, shade=0.6)
        elif rng.uniform() < 0.4:
            tip, _ = along(b, 0.98)
            for k in range(rng.integers(2, 5)):
                c.dot(tip + rng.uniform(-6, 6, 2).astype(np.float32), 3.6, jitter(LINGON_BERRY, rng, 0.1), shade=0.55)


# ---- building ---------------------------------------------------------------------------------------------------

PAINTERS = {
    "pine": [pine_spray, pine_single, pine_clump, pine_rosette],
    "spruce": [spruce_frond, spruce_curtain, spruce_clump, spruce_rosette],
    # heather: a sprig in leaf (most of a cushion), heather_dense: one in faded flower (a share of the sprigs).
    "plants": [lambda c, r: heather(c, r, 13, 0.0), lambda c, r: heather(c, r, 13, 0.55, 0.4), crowberry, fern,
               lambda c, r: grass(c, r, 0.22), lambda c, r: grass(c, r, 0.85, 64), juniper, moss,
               lambda c, r: vaccinium(c, r, "bilberry"), lambda c, r: vaccinium(c, r, "lingonberry")],
    "ground": [lambda c, r: litter(c, r, 40.0, False), lambda c, r: litter(c, r, 15.0, True), lichen_reindeer,
               lichen_rosettes],
    "birch": [birch_spray, birch_shoot, birch_clump, birch_rosette],
}


# Atlases rendered from modelled twigs (twigs.py) rather than painted: their PAINTERS entry is kept for the layout.
RENDERED = ("pine", "spruce", "birch")


def build(out_dir: Path, only=None) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    stats = {}
    for name, painters in PAINTERS.items():
        if only and name not in only:
            continue
        w, h, columns, rows = LAYOUT[name]
        if name == "plants":
            # Modelled blade by blade and leaf by leaf and rendered (herbs.py), the moss cell painted.
            import herbs
            herbs.build(out_dir, moss)
            albedo = out_dir / f"{name}_albedo.png"
            normal = out_dir / f"{name}_normal.png"
            stats[name] = {"size": [w, h], "cells": [c for c, v in CELLS.items() if v[0] == name],
                           "bytes": albedo.stat().st_size + normal.stat().st_size}
            continue
        if name in RENDERED:
            # Modelled needle by needle and rendered (twigs.py), not painted.
            import twigs
            twigs.build(out_dir, name)
            albedo = out_dir / f"{name}_albedo.png"
            normal = out_dir / f"{name}_normal.png"
            stats[name] = {"size": [w, h], "cells": [c for c, v in CELLS.items() if v[0] == name],
                           "bytes": albedo.stat().st_size + normal.stat().st_size}
            continue
        atlas = Atlas(w, h, columns, rows)
        for index, painter in enumerate(painters):
            rng = np.random.default_rng(1000 + 97 * index + sum(map(ord, name)))
            canvas = atlas.canvas()
            painter(canvas, rng)
            atlas.paste(index, canvas, harden=0.35)
        albedo = out_dir / f"{name}_albedo.png"
        normal = out_dir / f"{name}_normal.png"
        atlas.save(albedo, normal)
        stats[name] = {"size": [w, h], "cells": [c for c, v in CELLS.items() if v[0] == name],
                       "bytes": albedo.stat().st_size + normal.stat().st_size}
        print(f"ATLAS {name}: {w}x{h}, {albedo.stat().st_size // 1024} + {normal.stat().st_size // 1024} KB")
    return stats
