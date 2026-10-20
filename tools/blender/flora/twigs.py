"""Rendered twig atlases (LOOK_PLAYBOOK foliage; docs/research/materials_vegetation.md action 3: the Witcher 3 /
SpeedTree method): a Scots pine's shoots, a Norway spruce's (short stiff needles all round its twigs, in flat
sprays and hanging curtains) and a silver birch's pendulous twigs and small toothed leaves, modelled needle by needle as real thin geometry in Blender (paired needles
4-7 cm long, each a little three-sided prism that curls, set round the twig in a spiral, blue-green with paler new
growth, a few browned), assembled into the atlas's tufts and rendered orthographically with Cycles, each cell three
times: its colour (and coverage), its normals (camera space, so they are the card's tangent-space normals), and its
ambient occlusion, which is multiplied into the colour so a tuft's inside is dark and its needles stand out. Our own
geometry and renders: nothing downloaded is in the pixels.

Each atlas is 2 x 2 cells at 2048 x 2048 (textures.CELLS); a builder that returns four meshes fills its cell's quarters
(the pine's tufts and rising sprigs, true to size, for cards that face the camera: DECISIONS 120). Beside each atlas,
<atlas>_cells.json holds every cell's size in metres and its outline (an 8-sided fence round its foliage), which the
trees' cards are cut to. Deterministic: fixed seeds and a fixed sample count.
"""
from __future__ import annotations

import json
import math
import os
import random
import tempfile

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from paint import pad, write_png

CELL = 1024
SAMPLES = 24

# Linear colours (the render's emission; the view transform encodes them to sRGB).
NEEDLE_OLD = (0.030, 0.062, 0.044)
NEEDLE = (0.050, 0.098, 0.068)
NEEDLE_BLUE = (0.046, 0.090, 0.085)
NEEDLE_NEW = (0.13, 0.18, 0.065)
NEEDLE_DEAD = (0.30, 0.14, 0.045)
TWIG = (0.13, 0.068, 0.034)
TWIG_OLD = (0.085, 0.062, 0.045)
BUD = (0.28, 0.13, 0.05)


def rot(v: Vector, axis: Vector, angle: float) -> Vector:
    return Quaternion(axis.normalized(), angle) @ v


def perp(v: Vector) -> Vector:
    other = Vector((1, 0, 0)) if abs(v.x) < 0.9 else Vector((0, 0, 1))
    return v.cross(other).normalized()


class Mesh:
    """Triangles with a colour per vertex, gathered for one cell."""

    def __init__(self):
        self.verts: list = []
        self.faces: list = []
        self.cols: list = []

    def prism(self, points: list, radii: list, color, sides: int = 3, roll: float = 0.0, tip: bool = True):
        """A thin tube (`sides` round) along `points`, closed to a point at its end."""
        n = len(points)
        tangents = [(points[min(i + 1, n - 1)] - points[max(i - 1, 0)]).normalized() for i in range(n)]
        frame = perp(tangents[0])
        frame = rot(frame, tangents[0], roll)
        rings = []
        for i in range(n):
            frame = (frame - tangents[i] * frame.dot(tangents[i])).normalized()
            side = tangents[i].cross(frame)
            ring = []
            for k in range(sides):
                a = math.tau * k / sides
                ring.append(len(self.verts))
                self.verts.append(points[i] + (frame * math.cos(a) + side * math.sin(a)) * radii[i])
                self.cols.append(color)
            rings.append(ring)
        for i in range(n - 1):
            for k in range(sides):
                a, b = rings[i][k], rings[i][(k + 1) % sides]
                c, d = rings[i + 1][(k + 1) % sides], rings[i + 1][k]
                self.faces.append((a, b, c, d))
        if tip:
            t = len(self.verts)
            self.verts.append(points[-1] + tangents[-1] * radii[-1] * 2.0)
            self.cols.append(color)
            for k in range(sides):
                self.faces.append((rings[-1][k], rings[-1][(k + 1) % sides], t))

    def obj(self, name: str) -> bpy.types.Object:
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        attribute = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
        attribute.data.foreach_set("color", [c for col in self.cols for c in (*col, 1.0)])
        for poly in mesh.polygons:
            poly.use_smooth = True
        mesh.update()
        ob = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def shoot(m: Mesh, rng: random.Random, start: Vector, direction: Vector, length: float, needle=(0.034, 0.056),
          bare: float = 0.12, new: float = 0.3, scale: float = 1.0, spacing: float = 0.0017):
    """One Scots pine shoot: a twig curving a little, its needles in pairs every few millimetres in a spiral, leaving
    it forward at 30-60 degrees (closer and more forward toward the tip, where they crowd into a brush round the bud),
    each pair splaying apart and curling; older needles darker, the year's new growth at the tip paler."""
    d = direction.normalized()
    bend_axis = perp(d)
    curve = rng.uniform(-0.25, 0.25)
    pts = []
    steps = 8
    for i in range(steps + 1):
        f = i / steps
        dd = rot(d, bend_axis, curve * f)
        pts.append(start + dd * (length * f))
    r0, r1 = 0.0026 * scale, 0.0012 * scale
    twig_col = mix(TWIG_OLD, TWIG, 0.6)
    m.prism(pts, [r0 + (r1 - r0) * i / steps for i in range(steps + 1)], twig_col, sides=5, tip=False)
    # The bud.
    tip = pts[-1]
    m.prism([tip, tip + (pts[-1] - pts[-2]).normalized() * 0.009 * scale], [0.0028 * scale, 0.0015 * scale], BUD, sides=5)
    spacing = spacing / scale
    count = int(length * (1.0 - bare) / spacing)
    golden = 2.39996
    blue = rng.uniform(0.1, 0.55)
    for k in range(count):
        f = bare + (1.0 - bare) * (k + rng.uniform(0.0, 0.6)) / count
        i = min(int(f * steps), steps - 1)
        local_t = f * steps - i
        p = pts[i].lerp(pts[i + 1], local_t)
        t = (pts[i + 1] - pts[i]).normalized()
        around = perp(t)
        around = rot(around, t, k * golden)
        at_tip = max(0.0, (f - 0.8) / 0.2)
        elevation = math.radians(rng.uniform(32, 62) * (1.0 - 0.45 * at_tip))
        base_dir = (t * math.cos(elevation) + around * math.sin(elevation)).normalized()
        n_len = rng.uniform(*needle) * scale * (0.8 if at_tip > 0.6 else 1.0)
        age = 1.0 - f
        col = mix(NEEDLE, NEEDLE_BLUE, blue)
        col = mix(col, NEEDLE_OLD, max(0.0, age - 0.3) * 0.9)
        if new > 0.0:
            col = mix(col, NEEDLE_NEW, max(0.0, (f - (1.0 - new)) / new) * 0.65)
        if rng.random() < 0.025:
            col = NEEDLE_DEAD
        col = tuple(c * rng.uniform(0.85, 1.15) for c in col)
        for pair in (-1, 1):
            nd = rot(base_dir, t.cross(base_dir).normalized() if t.cross(base_dir).length > 1e-4 else around,
                     pair * math.radians(rng.uniform(4, 12)))
            nd = rot(nd, t, pair * math.radians(rng.uniform(6, 16)))
            curl_axis = nd.cross(t)
            curl_axis = curl_axis.normalized() if curl_axis.length > 1e-4 else perp(nd)
            curl = rng.uniform(-0.18, 0.12)
            q0 = p + around * r0
            q1 = q0 + nd * (n_len * 0.5)
            q2 = q1 + rot(nd, curl_axis, curl) * (n_len * 0.5)
            w = 0.0010 * scale
            m.prism([q0, q1, q2], [w, w * 0.95, w * 0.35], col, sides=3, roll=rng.uniform(0, math.tau), tip=False)
    return pts


def tuft(m: Mesh, rng: random.Random, base: Vector, direction: Vector, size: float, shoots=(3, 5), needle=(0.034, 0.056),
         spacing: float = 0.0017, spread=(28, 55), older: int = 0):
    """A twig's end: last year's shoot (with older needles) carrying a whorl of new shoots round its leader, spreading
    forward in three dimensions, so seen from the side it is a brush with depth, not a fan. `older` side shoots of the
    year before stand out of the old shoot's base, filling the tuft's middle."""
    d = direction.normalized()
    stem_len = size * rng.uniform(0.28, 0.36)
    stem = shoot(m, rng, base, d, stem_len, needle, bare=0.05, new=0.0, spacing=spacing)
    whorl = stem[-1]
    ahead = (stem[-1] - stem[-2]).normalized()
    shoot(m, rng, whorl, rot(ahead, perp(ahead), rng.uniform(-0.1, 0.1)), size * rng.uniform(0.55, 0.68), needle,
          spacing=spacing)
    count = rng.randint(*shoots)
    offset = rng.uniform(0, math.tau)
    for k in range(count):
        around = rot(perp(ahead), ahead, offset + k * math.tau / count + rng.uniform(-0.3, 0.3))
        sd = math.radians(rng.uniform(*spread))
        sd = (ahead * math.cos(sd) + around * math.sin(sd)).normalized()
        shoot(m, rng, whorl, sd, size * rng.uniform(0.35, 0.52), needle, bare=0.15, spacing=spacing)
    for k in range(older):
        around = rot(perp(d), d, offset + 0.5 + k * math.tau / max(older, 1) + rng.uniform(-0.4, 0.4))
        sd = math.radians(rng.uniform(50, 80))
        sd = (d * math.cos(sd) + around * math.sin(sd)).normalized()
        shoot(m, rng, stem[1], sd, size * rng.uniform(0.3, 0.42), needle, bare=0.1, new=0.0, spacing=spacing)


def centre(m: Mesh, margin: float = 1.06) -> float:
    """Moves the mesh so its outline (seen down -Z) is in the middle, and returns the side of the square that holds it
    with a little room: the cell's size in metres."""
    xs = [p.x for p in m.verts]
    ys = [p.y for p in m.verts]
    shift = Vector((-(min(xs) + max(xs)) * 0.5, -(min(ys) + max(ys)) * 0.5, 0.0))
    m.verts = [p + shift for p in m.verts]
    return max(max(xs) - min(xs), max(ys) - min(ys)) * margin


# A Scots pine's needles are long (4-7 cm) and stiff: they curl little; a pair every 1.2 mm along the shoot.
PINE_NEEDLE = (0.040, 0.066)
PINE_SPACING = 0.0012


def cell_tufts(rng):
    """Four branch ends (a quarter of the cell each), every one a whorl of shoots on last year's shoot seen from a
    different side, so that each is a bristly burst of needle brushes radiating from a dark middle: a Scots pine's
    tuft at the end of a twig as it reads from any side (the cards stand facing the camera, nordic_needles.gdshader).
    True to size (about 0.3 m across): the trees place them unscaled, so no tuft is a magnified twig."""
    cells = []
    heads = [Vector((0.15, 0.45, 0.88)), Vector((-0.35, 0.8, 0.5)), None, Vector((0.55, 0.75, 0.3))]
    for k, head in enumerate(heads):
        m = Mesh()
        if head is None:
            # Two branch ends side by side, the commonest sight in a pad.
            for side, d in ((-1, Vector((-0.5, 0.55, 0.65))), (1, Vector((0.45, 0.7, 0.55)))):
                tuft(m, rng, Vector((side * 0.035, -0.03, 0.0)), d, rng.uniform(0.24, 0.28), (4, 6), PINE_NEEDLE,
                     PINE_SPACING, (35, 70), 2)
        else:
            tuft(m, rng, Vector((0.0, 0.0, 0.0)), head, rng.uniform(0.27, 0.32), (5, 7), PINE_NEEDLE, PINE_SPACING,
                 (35, 70), 3)
        cells.append((m, centre(m)))
    return cells


def cell_brushes(rng):
    """Four sprigs seen from the side, each two to four of the year's shoots rising together, their bases hidden in the
    pad (Scots pine's shoots turn up at a branch's end): the bristly upper edge of a pad. They stand turning about the
    vertical toward the camera."""
    cells = []
    for k in range(4):
        m = Mesh()
        count = 2 + k % 3
        for j in range(count):
            x = -0.06 + 0.12 * (j + rng.uniform(0.2, 0.8)) / count
            d = Vector((x * 4.0 + rng.uniform(-0.3, 0.3), 1.0, rng.uniform(-0.4, 0.4))).normalized()
            shoot(m, rng, Vector((x * 0.5, rng.uniform(-0.02, 0.0), 0.0)), d, rng.uniform(0.09, 0.15), PINE_NEEDLE, bare=0.0, new=0.4,
                  spacing=PINE_SPACING)
        cells.append((m, centre(m)))
    return cells


def cell_clump(rng):
    """Tufts gathered into a flattish mound seen from the side, its foliage in the lower 78% of the cell (the LOD1
    cards' PINE_CLUMP_SUB)."""
    m = Mesh()
    S = 0.7
    floor = -S * 0.5 + S * 0.05
    for k in range(22):
        x = rng.uniform(-0.38, 0.38) * S
        z = rng.uniform(-0.25, 0.25) * S
        lean = Vector((x / S * 1.8 + rng.uniform(-0.3, 0.3), 1.0, z / S + rng.uniform(-0.3, 0.3))).normalized()
        size = S * rng.uniform(0.36, 0.5) * (1.0 - 0.4 * abs(x) / (0.38 * S))
        tuft(m, rng, Vector((x * 0.6, floor + rng.uniform(0.0, 0.12) * S, z)), lean, size, (3, 5), PINE_NEEDLE,
             PINE_SPACING, (30, 60), 1)
    return m, S


def cell_rosette(rng):
    """Branch ends seen from above, centred: whorls radiating round a leader, and more round them, as a pad's top."""
    m = Mesh()
    S = 0.5
    for k in range(13):
        a = k * math.tau / 9 + rng.uniform(-0.4, 0.4)
        out = Vector((math.cos(a), math.sin(a), 0.0))
        r = S * (0.02 + 0.12 * (k >= 3) + 0.06 * (k >= 8) + rng.uniform(0.0, 0.05))
        tuft(m, rng, out * r + Vector((0, 0, -0.2)), (out * rng.uniform(0.5, 1.1) + Vector((0, 0, 1.0))).normalized(),
             S * rng.uniform(0.3, 0.4), (4, 6), PINE_NEEDLE, PINE_SPACING, (35, 65), 1)
    return m, S


PINE_CELLS = [cell_tufts, cell_brushes, cell_clump, cell_rosette]


# ---- Norway spruce ----------------------------------------------------------------------------------------------

SPRUCE_NEEDLE = (0.022, 0.048, 0.030)
SPRUCE_OLD = (0.016, 0.034, 0.022)
SPRUCE_NEW = (0.075, 0.125, 0.050)
SPRUCE_TWIG = (0.15, 0.085, 0.045)


def spruce_shoot(m: Mesh, rng: random.Random, start: Vector, direction: Vector, length: float, flat: Vector | None = None,
                 needle=(0.013, 0.022), new: float = 0.22):
    """A Norway spruce shoot: an orange-brown twig densely set all round with short, stiff, four-sided needles leaving
    it at 45-80 degrees, those on its underside swept up and to the sides (so a frond seen from above is full and from
    below shows its twig), darker toward its base, the year's growth at its tip fresher."""
    d = direction.normalized()
    bend_axis = perp(d)
    curve = rng.uniform(-0.12, 0.12)
    steps = 5
    pts = [start + rot(d, bend_axis, curve * i / steps) * (length * i / steps) for i in range(steps + 1)]
    m.prism(pts, [0.0016 - 0.0008 * i / steps for i in range(steps + 1)], SPRUCE_TWIG, sides=4, tip=False)
    up = flat if flat is not None else perp(d)
    spacing = 0.0011
    count = int(length * 0.97 / spacing)
    for k in range(count):
        f = 0.03 + 0.97 * (k + rng.uniform(0.0, 0.5)) / count
        i = min(int(f * steps), steps - 1)
        p = pts[i].lerp(pts[i + 1], f * steps - i)
        t = (pts[i + 1] - pts[i]).normalized()
        around = rot(perp(t), t, k * 2.39996)
        # Needles pointing down are swept up toward the sides.
        below = around.dot(up)
        if below < -0.2:
            around = (around - up * below * 1.3).normalized()
        elevation = math.radians(rng.uniform(45, 80))
        nd = (t * math.cos(elevation) + around * math.sin(elevation)).normalized()
        n_len = rng.uniform(*needle) * (0.75 if f > 0.9 else 1.0)
        col = mix(SPRUCE_NEEDLE, SPRUCE_OLD, max(0.0, 0.6 - f) * 1.2)
        if new > 0.0:
            col = mix(col, SPRUCE_NEW, max(0.0, (f - (1.0 - new)) / new) * 0.7)
        col = tuple(c * rng.uniform(0.85, 1.15) for c in col)
        q0 = p + around * 0.0012
        q1 = q0 + nd * n_len
        m.prism([q0, q1], [0.00065, 0.0002], col, sides=3, roll=rng.uniform(0, math.tau), tip=False)
    return pts


def spruce_frond(m: Mesh, rng: random.Random, base: Vector, direction: Vector, length: float, plane: Vector):
    """A flat spray: a leading shoot with side shoots alternating in its plane (normal `plane`), longest near the base,
    the longer ones with a shoot or two of their own."""
    d = direction.normalized()
    lead = spruce_shoot(m, rng, base, d, length, plane)
    side_axis = plane.cross(d).normalized()
    count = int(length / 0.026)
    for k in range(count):
        f = 0.08 + 0.85 * (k + rng.uniform(0.2, 0.8)) / count
        i = min(int(f * 5), 4)
        p = lead[i].lerp(lead[i + 1], f * 5 - i)
        s = 1 if k % 2 else -1
        angle = math.radians(rng.uniform(42, 62))
        sd = (d * math.cos(angle) + side_axis * s * math.sin(angle)).normalized()
        sd = rot(sd, d, rng.uniform(-0.25, 0.25))
        sl = length * (0.5 * (1.0 - f) + 0.1) * rng.uniform(0.85, 1.15)
        sub = spruce_shoot(m, rng, p, sd, sl, plane, new=0.3)
        if sl > 0.06:
            for j, side_sign in ((2, s), (3, -s)):
                if side_sign != s and rng.random() < 0.4:
                    continue
                q = sub[j]
                s2 = (sd * 0.7 + side_axis * side_sign * 0.7).normalized()
                spruce_shoot(m, rng, q, s2, sl * rng.uniform(0.35, 0.5), plane, new=0.35)


def cell_spruce_frond(rng):
    m = Mesh()
    S = 0.5
    spruce_frond(m, rng, Vector((0.0, -S * 0.49, 0.0)), Vector((0.03, 1.0, 0.0)), S * 0.92, Vector((0.0, 0.0, 1.0)))
    return m, S


def cell_spruce_curtain(rng):
    """A branch across the top of the cell with twigs hanging from it (the comb form)."""
    m = Mesh()
    S = 0.5
    y = S * 0.42
    spruce_shoot(m, rng, Vector((-S * 0.5, y, 0.0)), Vector((1.0, rng.uniform(-0.05, 0.05), 0.0)), S, Vector((0, 0, 1)),
                 new=0.0)
    x = -S * 0.44
    while x < S * 0.44:
        hang = S * rng.uniform(0.45, 0.78)
        d = Vector((rng.uniform(-0.25, 0.25), -1.0, rng.uniform(-0.3, 0.3))).normalized()
        spruce_frond(m, rng, Vector((x, y, 0.0)), d, hang, Vector((rng.uniform(-0.4, 0.4), 0.0, 1.0)).normalized())
        x += S * rng.uniform(0.06, 0.1)
    return m, S


def cell_spruce_clump(rng):
    """Fronds stacked into a dense clump, for the cards that stand for a whole branch."""
    m = Mesh()
    S = 0.8
    for k in range(13):
        x = rng.uniform(-0.3, 0.3) * S
        base = Vector((x * 0.5, -S * 0.48 + rng.uniform(0.0, 0.25) * S, rng.uniform(-0.2, 0.2) * S))
        d = Vector((x / S * 1.4 + rng.uniform(-0.2, 0.2), 1.0, 0.0)).normalized()
        spruce_frond(m, rng, base, d, S * rng.uniform(0.45, 0.62), Vector((rng.uniform(-0.5, 0.5), 0.0, 1.0)).normalized())
    return m, S


def cell_spruce_rosette(rng):
    """A tier seen from above: fronds radiating from the middle."""
    m = Mesh()
    S = 0.8
    for k in range(9):
        a = k * math.tau / 9 + rng.uniform(-0.25, 0.25)
        out = Vector((math.cos(a), math.sin(a), rng.uniform(-0.15, 0.05))).normalized()
        spruce_frond(m, rng, out * S * 0.04, out, S * rng.uniform(0.38, 0.47), Vector((0.0, 0.0, 1.0)))
    return m, S


SPRUCE_CELLS = [cell_spruce_frond, cell_spruce_curtain, cell_spruce_clump, cell_spruce_rosette]


# ---- silver birch -----------------------------------------------------------------------------------------------

# Small leaves (3-5 cm, ovate to triangular, pointed, toothed) alternate along fine, dark, hanging twigs: a birch's
# crown is a haze of pendulous strands with the sky through it, not clumps. Late September: a few leaves turning.
BIRCH_LEAF = (0.070, 0.125, 0.028)
BIRCH_LEAF_DARK = (0.040, 0.080, 0.020)
BIRCH_LEAF_PALE = (0.115, 0.170, 0.045)
BIRCH_LEAF_YELLOW = (0.30, 0.25, 0.035)
BIRCH_TWIG = (0.060, 0.032, 0.024)


def leaf(m: Mesh, base: Vector, along: Vector, face: Vector, length: float, width: float, color, fold: float = 0.15):
    """A birch leaf: ovate-triangular, pointed, its edge toothed, folded a little along its midrib, from `base` along
    `along`, its blade facing `face`."""
    a = along.normalized()
    side = face.cross(a).normalized()
    n = a.cross(side).normalized()
    centre = len(m.verts)
    m.verts.append(base)
    m.cols.append(color)
    outline = []
    steps = 10
    for k in range(steps + 1):
        t = k / steps
        # Widest a third of the way up, to a point at the tip; every other point a tooth out.
        half = width * 0.5 * math.sin(math.pi * min(1.0, t * 1.35) ** 0.8) * (1.0 - t) ** 0.35 * (1.06 if k % 2 else 0.97)
        outline.append((t, half))
    right, left = [], []
    for t, half in outline:
        mid = base + a * (length * t)
        for sign, row in ((1, right), (-1, left)):
            row.append(len(m.verts))
            m.verts.append(mid + side * (sign * half) + n * (half * fold))
            m.cols.append(color)
    rib = []
    for t, half in outline:
        rib.append(len(m.verts))
        m.verts.append(base + a * (length * t))
        m.cols.append(color)
    for k in range(steps):
        m.faces.append((rib[k], right[k], right[k + 1], rib[k + 1]))
        m.faces.append((rib[k], rib[k + 1], left[k + 1], left[k]))


def strand(m: Mesh, rng: random.Random, start: Vector, direction: Vector, length: float, view: Vector = Vector((0, 0, 1)),
           yellow: float = 0.1, down: Vector = Vector((0, -1, 0))):
    """A pendulous birch twig: from `start` it bends down under its own weight into a hanging strand, thin and dark, with
    a leaf every two or three centimetres on alternate sides (on a short stalk, hanging a little), the leaves facing
    about the viewer (`view`) or turned away, a few gone yellow."""
    pts = [start.copy()]
    d = direction.normalized()
    steps = max(4, int(length / 0.03))
    for i in range(steps):
        # Gravity: each piece turns a little more toward straight down.
        d = (d + down * 0.22 + Vector((rng.uniform(-0.06, 0.06), rng.uniform(-0.03, 0.03), rng.uniform(-0.06, 0.06)))).normalized()
        pts.append(pts[-1] + d * (length / steps))
    m.prism(pts, [0.0011 - 0.0006 * i / steps for i in range(steps + 1)], BIRCH_TWIG, sides=4, tip=False)
    total = sum((pts[i] - pts[i - 1]).length for i in range(1, len(pts)))
    f = rng.uniform(0.04, 0.12)
    side = 1
    while f < 0.98:
        i = min(int(f * steps), steps - 1)
        p = pts[i].lerp(pts[i + 1], f * steps - i)
        t = (pts[i + 1] - pts[i]).normalized()
        out = perp(t)
        out = rot(out, t, side * math.pi * 0.5 + rng.uniform(-0.5, 0.5))
        stalk = (out * 0.8 + t * 0.5 + down * 0.3).normalized()
        q = p + stalk * rng.uniform(0.008, 0.016)
        m.prism([p, q], [0.0006, 0.0005], BIRCH_TWIG, sides=3, tip=False)
        along = (stalk * 0.6 + t * 0.6 + down * 0.25).normalized()
        face = (view * rng.uniform(0.4, 1.0) + Vector((rng.uniform(-1, 1), rng.uniform(-0.6, 0.6), rng.uniform(-1, 1))) * 0.6).normalized()
        size = rng.uniform(0.028, 0.048) * (0.75 + 0.25 * min(1.0, f * 3.0))
        roll = rng.random()
        color = mix(BIRCH_LEAF, BIRCH_LEAF_DARK, rng.uniform(0.0, 0.7))
        color = mix(color, BIRCH_LEAF_PALE, rng.uniform(0.0, 0.5) * (1.0 - f))
        if roll < yellow:
            color = mix(color, BIRCH_LEAF_YELLOW, rng.uniform(0.5, 1.0))
        color = tuple(c * rng.uniform(0.88, 1.12) for c in color)
        leaf(m, q, along, face, size, size * rng.uniform(0.62, 0.78), color, rng.uniform(0.05, 0.25))
        f += rng.uniform(0.014, 0.024) / max(total, 0.05)
        side = -side
    return pts


def branchlet(m: Mesh, rng: random.Random, base: Vector, direction: Vector, length: float, hangs: int, hang: tuple,
              view: Vector = Vector((0, 0, 1)), down: Vector = Vector((0, -1, 0))):
    """A birch branchlet: a thin twig arching out and over, hung along its outer two thirds with `hangs` strands."""
    pts = [base.copy()]
    d = direction.normalized()
    steps = 8
    for i in range(steps):
        d = (d + down * 0.12 + Vector((rng.uniform(-0.05, 0.05), rng.uniform(-0.03, 0.03), rng.uniform(-0.05, 0.05)))).normalized()
        pts.append(pts[-1] + d * (length / steps))
    m.prism(pts, [0.0022 - 0.0012 * i / steps for i in range(steps + 1)], BIRCH_TWIG, sides=5, tip=False)
    for k in range(hangs):
        f = 0.3 + 0.7 * (k + rng.uniform(0.1, 0.9)) / hangs
        i = min(int(f * steps), steps - 1)
        p = pts[i].lerp(pts[i + 1], f * steps - i)
        t = (pts[i + 1] - pts[i]).normalized()
        start = (t * 0.6 + down * 0.3 + Vector((rng.uniform(-0.4, 0.4), rng.uniform(-0.2, 0.2), rng.uniform(-0.4, 0.4)))).normalized()
        strand(m, rng, p, start, rng.uniform(*hang), view, down=down)
    # Its tip goes on as a strand too.
    strand(m, rng, pts[-1], d, rng.uniform(*hang) * 0.8, view, down=down)


def cell_birch_spray(rng):
    """A branchlet from the side, arching out to the right and over, its strands hanging."""
    m = Mesh()
    branchlet(m, rng, Vector((0, 0, 0)), Vector((0.8, 0.55, 0.1)), 0.3, 10, (0.16, 0.34))
    branchlet(m, rng, Vector((0.05, -0.02, 0.03)), Vector((0.5, 0.75, -0.3)), 0.22, 6, (0.12, 0.26))
    return m, centre(m)


def cell_birch_shoot(rng):
    """Strands hanging side by side from a short twig: the birch's weeping curtain."""
    m = Mesh()
    twig = [Vector((-0.1 + 0.2 * i / 4, 0.02 * math.sin(i), 0.0)) for i in range(5)]
    m.prism(twig, [0.0016] * 5, BIRCH_TWIG, sides=4, tip=False)
    for k in range(5):
        x = -0.08 + 0.16 * (k + rng.uniform(0.2, 0.8)) / 5
        strand(m, rng, Vector((x, 0.0, 0.0)), Vector((rng.uniform(-0.3, 0.3), -0.4, rng.uniform(-0.2, 0.2))),
               rng.uniform(0.32, 0.5))
    return m, centre(m)


def cell_birch_clump(rng):
    """A mass of the crown from the side: branchlets arching up and out from low in the middle, strands hanging."""
    m = Mesh()
    for k in range(9):
        a = rng.uniform(-1.0, 1.0)
        d = Vector((a, 0.9 + rng.uniform(0, 0.4), rng.uniform(-0.4, 0.4))).normalized()
        branchlet(m, rng, Vector((a * 0.05, rng.uniform(-0.05, 0.05), 0)), d, rng.uniform(0.3, 0.45), 9, (0.15, 0.32))
    return m, centre(m)


def cell_birch_rosette(rng):
    """A mass from above: branchlets radiating, their leaves seen from above."""
    m = Mesh()
    for k in range(9):
        a = k * math.tau / 9 + rng.uniform(-0.3, 0.3)
        d = Vector((math.cos(a), math.sin(a), rng.uniform(0.0, 0.3))).normalized()
        branchlet(m, rng, Vector((0, 0, 0)), d, rng.uniform(0.25, 0.38), 8, (0.12, 0.22), Vector((0, 0, 1)),
                  down=Vector((0, 0, -1)))
    return m, centre(m)


BIRCH_CELLS = [cell_birch_spray, cell_birch_shoot, cell_birch_clump, cell_birch_rosette]



# ---- rendering --------------------------------------------------------------------------------------------------

def _scene(size: float):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = SAMPLES
    scene.cycles.use_denoising = False
    scene.cycles.seed = 7
    scene.cycles.max_bounces = 0
    scene.render.film_transparent = True
    scene.render.resolution_x = CELL
    scene.render.resolution_y = CELL
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "16"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    scene.view_settings.gamma = 1.0
    if scene.world is None:
        scene.world = bpy.data.worlds.new("World")
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0, 0, 0, 1)
        bg.inputs[1].default_value = 0.0
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = size
    cam_data.clip_start = 0.01
    cam_data.clip_end = 10.0
    cam = bpy.data.objects.new("cam", cam_data)
    cam.location = (0.0, 0.0, 3.0)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return scene


def _material(kind: str) -> bpy.types.Material:
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    emit = nodes.new("ShaderNodeEmission")
    emit.inputs[1].default_value = 1.0
    links.new(emit.outputs[0], out.inputs[0])
    if kind == "color":
        attr = nodes.new("ShaderNodeAttribute")
        attr.attribute_name = "Col"
        links.new(attr.outputs[0], emit.inputs[0])
    elif kind == "normal":
        geo = nodes.new("ShaderNodeNewGeometry")
        sep = nodes.new("ShaderNodeSeparateXYZ")
        links.new(geo.outputs["Normal"], sep.inputs[0])
        sign = nodes.new("ShaderNodeMath")
        sign.operation = "SIGN"
        links.new(sep.outputs[2], sign.inputs[0])
        flip = nodes.new("ShaderNodeVectorMath")
        flip.operation = "SCALE"
        links.new(geo.outputs["Normal"], flip.inputs[0])
        links.new(sign.outputs[0], flip.inputs["Scale"])
        half = nodes.new("ShaderNodeVectorMath")
        half.operation = "MULTIPLY_ADD"
        half.inputs[1].default_value = (0.5, 0.5, 0.5)
        half.inputs[2].default_value = (0.5, 0.5, 0.5)
        links.new(flip.outputs[0], half.inputs[0])
        links.new(half.outputs[0], emit.inputs[0])
    else:
        ao = nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 16
        ao.inputs["Distance"].default_value = 0.035
        links.new(ao.outputs["AO"], emit.inputs[0])
    return mat


def _render(path: str) -> np.ndarray:
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(path)
    image.colorspace_settings.name = "Non-Color"
    w, h = image.size
    pixels = np.array(image.pixels[:], np.float32).reshape(h, w, 4)[::-1]
    bpy.data.images.remove(image)
    return pixels


def _linear(v: np.ndarray) -> np.ndarray:
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def render_mesh(mesh: Mesh, size: float, resolution: int, work: str, tag: str):
    """One cell (or a quarter of one) of `resolution` pixels showing `size` metres: (sRGB colour with the occlusion in
    it, alpha, tangent-space normal), row 0 at the top."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = mesh.obj("twig")
    _scene(size)
    bpy.context.scene.render.resolution_x = resolution
    bpy.context.scene.render.resolution_y = resolution
    passes = {}
    for kind in ("color", "normal", "ao"):
        ob.data.materials.clear()
        ob.data.materials.append(_material(kind))
        passes[kind] = _render(os.path.join(work, f"{tag}_{kind}.png"))
    alpha = passes["color"][..., 3]
    solid = alpha > 1e-3
    color = passes["color"][..., :3]
    normal = _linear(passes["normal"][..., :3]) * 2.0 - 1.0
    ao = _linear(passes["ao"][..., 0])
    # The occlusion into the colour (a tuft's inside dark), not quite all of it: the shader adds the crown's own.
    color = np.where(solid[..., None], color * (0.5 + 0.5 * ao[..., None]), 0.0)
    normal = np.where(solid[..., None], normal * 0.75 + np.array([0.0, 0.0, 0.25], np.float32), np.array([0.0, 0.0, 1.0]))
    normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-4)
    color = pad(color, alpha > 0.3)
    # Fade the alpha out toward the cell's border, so no needle is cut off by it and the mipmaps don't bleed.
    n = resolution
    ys = np.arange(n, dtype=np.float32)[:, None] + 0.5
    xs = np.arange(n, dtype=np.float32)[None, :] + 0.5
    edge = np.minimum(np.minimum(xs, n - xs), np.minimum(ys, n - ys))
    alpha = alpha * np.clip((edge - n / 170.0) / (n / 73.0), 0.0, 1.0)
    print(f"ATLAS cell {tag}: {len(mesh.faces)} faces, {size:.3f} m, coverage {alpha.mean():.2f}")
    return np.clip(color, 0, 1), np.clip(alpha, 0, 1), normal


def outline(alpha: np.ndarray, directions: int = 8, cut: float = 0.02) -> list:
    """The cell's foliage fenced by `directions` straight sides (an 8-DOP): its corners, counter-clockwise, as fractions
    of the cell (u right, v up). A card cut to it draws a third less empty, alpha-tested fill than a square
    (research/materials_vegetation.md 5.1: SpeedTree's cutout)."""
    h, w = alpha.shape
    ys, xs = np.nonzero(alpha > cut)
    if len(xs) == 0:
        return [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]]
    u = (xs + 0.5) / w
    v = 1.0 - (ys + 0.5) / h
    normals = [(math.cos(math.tau * k / directions), math.sin(math.tau * k / directions)) for k in range(directions)]
    reach = [float(np.max(u * nx + v * ny)) + 2.0 / w for nx, ny in normals]
    corners = []
    for k in range(directions):
        (ax, ay), (bx, by) = normals[k], normals[(k + 1) % directions]
        ra, rb = reach[k], reach[(k + 1) % directions]
        det = ax * by - ay * bx
        x = (ra * by - rb * ay) / det
        y = (ax * rb - bx * ra) / det
        corners.append([round(min(max(x, 0.0), 1.0), 4), round(min(max(y, 0.0), 1.0), 4)])
    return corners


def build_pine(out_dir, cells=PINE_CELLS, name: str = "pine"):
    """Renders an atlas (2 x 2 cells of CELL, a builder returning four meshes filling its cell's quarters) to
    <out_dir>/<name>_albedo.png and _normal.png, and each cell's size in metres and outline to <name>_cells.json."""
    columns = rows = 2
    W = CELL * columns
    color = np.zeros((W, W, 3), np.float32)
    alpha = np.zeros((W, W), np.float32)
    normal = np.zeros((W, W, 3), np.float32)
    normal[..., 2] = 1.0
    meta = {}
    with tempfile.TemporaryDirectory(prefix="agora_twigs_") as work:
        for index, builder in enumerate(cells):
            built = builder(random.Random(4100 + index * 31))
            column, row = index % columns, index // columns
            y0, x0 = row * CELL, column * CELL
            if isinstance(built, list):
                half = CELL // 2
                meta[str(index)] = []
                for k, (mesh, size) in enumerate(built):
                    c, a, n = render_mesh(mesh, size, half, work, f"{builder.__name__}{k}")
                    ys, xs = y0 + (k // 2) * half, x0 + (k % 2) * half
                    color[ys:ys + half, xs:xs + half] = c
                    alpha[ys:ys + half, xs:xs + half] = a
                    normal[ys:ys + half, xs:xs + half] = n
                    meta[str(index)].append({"size": round(size, 4), "outline": outline(a)})
            else:
                mesh, size = built
                c, a, n = render_mesh(mesh, size, CELL, work, builder.__name__)
                color[y0:y0 + CELL, x0:x0 + CELL] = c
                alpha[y0:y0 + CELL, x0:x0 + CELL] = a
                normal[y0:y0 + CELL, x0:x0 + CELL] = n
                meta[str(index)] = {"size": round(size, 4), "outline": outline(a)}
    rgba = np.concatenate([color, alpha[..., None]], axis=-1)
    write_png(str(out_dir / f"{name}_albedo.png"), (rgba * 255.0 + 0.5).astype(np.uint8))
    write_png(str(out_dir / f"{name}_normal.png"), (np.clip(normal * 0.5 + 0.5, 0, 1) * 255.0 + 0.5).astype(np.uint8))
    (out_dir / f"{name}_cells.json").write_text(json.dumps(meta, indent=1) + "\n")
    print(f"ATLAS {name}: {W}x{W} rendered")


ATLASES = {"pine": PINE_CELLS, "spruce": SPRUCE_CELLS, "birch": BIRCH_CELLS}


def build(out_dir, name: str):
    build_pine(out_dir, ATLASES[name], name)
