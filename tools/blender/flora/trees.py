"""The Nordic conifers: Scots pines (old, young, wind-bent on a skerry), Norway spruces (tall, middling, small) and a
dead pine, each grown from a seed into a skeleton (trunk, limbs, twigs) clothed in needle cards, at three levels of
detail sharing its silhouette:

  LOD0  bark tubes and every foliage card: each tuft of a pine a dense rosette lying under sprays and a shoot, each
        spruce branch its fronds (and the twigs hanging from it) segment by segment
  LOD1  the trunk and main limbs, and fewer, larger clump cards where LOD0's tufts and fronds are
  LOD2  the trunk and a handful of big clump cards (lying and crossed, so it reads from the side and from above),
        or a conical tree's tiers as ragged textured cones

Godot's axes (metres, +Y up), the trunk's base at the origin; geom.Geo turns them into Blender's on export.
"""
from __future__ import annotations

import math
import random

import numpy as np
from mathutils import Quaternion, Vector

import textures
from geom import UP, Density, Geo, perpendicular, smoothstep

DOWN = Vector((0.0, -1.0, 0.0))
PINE_CLUMP_SUB = (0.0, 0.0, 1.0, 0.78)   # the pine clump cell's foliage fills its lower 78%


def rotate(v: Vector, axis: Vector, angle: float) -> Vector:
    return Quaternion(axis.normalized(), angle) @ v


def horizontal(v: Vector) -> Vector:
    h = Vector((v.x, 0.0, v.z))
    return h.normalized() if h.length > 1e-5 else Vector((1.0, 0.0, 0.0))


def lerp(a, b, t):
    return a + (b - a) * t


def table(values: list[float], u: float) -> float:
    """Piecewise linear through `values` spread evenly over 0..1."""
    x = min(max(u, 0.0), 1.0) * (len(values) - 1)
    i = min(int(x), len(values) - 2)
    return lerp(values[i], values[i + 1], x - i)


def wander_path(start: Vector, direction: Vector, length: float, steps: int, rng, wander=0.18, up_curve=0.0,
                gravity=0.0) -> list[Vector]:
    """A limb's path: `steps` straight pieces, each turned a little at random (`wander` radians), bending up by
    `up_curve` and down by `gravity` (radians over the whole length)."""
    points = [start.copy()]
    d = direction.normalized()
    for i in range(steps):
        axis = rotate(perpendicular(d), d, rng.uniform(0, math.tau))
        d = rotate(d, axis, rng.uniform(-wander, wander))
        bend = (up_curve - gravity) / steps
        side = d.cross(UP)
        if side.length > 1e-4:
            d = rotate(d, side.normalized(), -bend)
        points.append(points[-1] + d * (length / steps))
    return points


def taper(count: int, start: float, end: float, power: float = 1.0) -> list[float]:
    return [start + (end - start) * (i / max(count - 1, 1)) ** power for i in range(count)]


def point_along(points: list[Vector], f: float) -> tuple[Vector, Vector]:
    """The point and unit direction a fraction `f` of the way along a polyline (by length)."""
    lengths = [0.0]
    for i in range(1, len(points)):
        lengths.append(lengths[-1] + (points[i] - points[i - 1]).length)
    target = min(max(f, 0.0), 1.0) * lengths[-1]
    for i in range(1, len(points)):
        if lengths[i] >= target or i == len(points) - 1:
            seg = max(lengths[i] - lengths[i - 1], 1e-6)
            t = min(max((target - lengths[i - 1]) / seg, 0.0), 1.0)
            d = (points[i] - points[i - 1]).normalized()
            return points[i - 1].lerp(points[i], t), d
    return points[-1], (points[-1] - points[-2]).normalized()


def length_of(points: list[Vector]) -> float:
    return sum((points[i] - points[i - 1]).length for i in range(1, len(points)))


def resample(points: list[Vector], count: int) -> list[Vector]:
    return [point_along(points, i / (count - 1))[0] for i in range(count)]


class Clump:
    """A tuft of foliage at a twig: where, which way the twig runs, how big, and which twig (group) it is on."""

    def __init__(self, centre: Vector, axis: Vector, size: float, group: int, rnd: float, sphere=None):
        self.centre = centre
        self.axis = axis
        self.size = size
        self.group = group
        self.rnd = rnd
        # The pad it belongs to (geom.Geo.card's `sphere`: centre, radius, weight), for its round normals.
        self.sphere = sphere
        # The limb it sways with (geom.Geo.set_pivot), set by Tree.add_clump.
        self.pivot = (0.0, 0.0, 0.0, 0.0)


def assign_spheres(clumps: list, weight: float = 0.45, drop: float = 0.35):
    """Gives every clump without a pad of its own its group's (a twig's, a limb's): the group's middle, lowered by
    `drop` of its size, so each group of tufts shades as one mass, lit on top."""
    groups: dict = {}
    for c in clumps:
        if c.sphere is None:
            groups.setdefault(c.group, []).append(c)
    for members in groups.values():
        centre = sum((c.centre for c in members), Vector()) / len(members)
        reach = max([(c.centre - centre).length for c in members] + [0.0]) + sum(c.size for c in members) / len(members) * 0.5
        sphere = (centre - UP * (reach * drop), max(reach, 0.2), weight)
        for c in members:
            c.sphere = sphere


class Tree:
    """One tree's three levels of detail, and what they are drawn from."""

    def __init__(self, name: str, seed: int, height: float, needles: str | None = "pine"):
        self.name = name
        self.rng = random.Random(seed)
        self.height = height
        self.lods = [Geo(), Geo(), Geo()]
        self.clumps: list[Clump] = []
        self.trunk: list[Vector] = []
        self.needles = needles  # which atlas the needle cards use: "pine", "spruce", "birch" or "plants"; None for none
        # The cells the tufts' cards (pine_tuft, pine_lod1, masses) are cut from: the birch's atlas has the pine's layout.
        self.cells = "birch" if needles == "birch" else "pine"
        self.max_reach = 1.0
        # How many rendered tufts (pine_tuft) a clump of foliage holds, per square metre of its size; and LOD0's tufts
        # as they were placed (centre, size, random, wind, outward, pad, pivot), for LOD1's.
        self.tuft_density = 1.0
        self.boards: list = []

    # ---- shared pieces --------------------------------------------------------------------------------------------

    def pivot(self, at: Vector | None, flex: float = 0.0):
        """What is grown from now on sways with the limb whose base is `at` (None: with the trunk alone), at every
        level of detail."""
        for geo in self.lods:
            geo.set_pivot(at, flex)

    def add_clump(self, clump: "Clump"):
        clump.pivot = self.lods[0].state["pivot"]
        self.clumps.append(clump)

    def axis_at(self, y: float) -> Vector:
        """The trunk's centre at height y."""
        pts = self.trunk
        for i in range(1, len(pts)):
            if pts[i].y >= y:
                t = (y - pts[i - 1].y) / max(pts[i].y - pts[i - 1].y, 1e-6)
                return pts[i - 1].lerp(pts[i], min(max(t, 0.0), 1.0))
        return pts[-1].copy()

    def outward(self, p: Vector, up: float = 0.55) -> Vector:
        """Out of the crown at p: away from the trunk, and up."""
        out = p - self.axis_at(p.y)
        out.y = 0.0
        out = out.normalized() if out.length > 1e-4 else Vector((0, 0, 0))
        return (out * 0.85 + UP * up).normalized()

    def wind(self, p: Vector, tip: bool = False) -> float:
        reach = (p - self.axis_at(p.y))
        reach.y = 0.0
        return min(1.0, 0.25 + 0.6 * reach.length / self.max_reach + (0.15 if tip else 0.0))

    def bark_color(self, orange_from: float | None, wind_scale: float = 0.15, foot: float = 2.6):
        """Bark's vertex colour: r occlusion, g wind, b how much of the trunk's foot it is (1 at the ground, the old
        furrowed, mossy bark, gone by `foot` metres up), a how orange (a pine's thin upper bark)."""
        def color(t, p):
            orange = 0.0 if orange_from is None else smoothstep(orange_from, orange_from + 0.2 * self.height, p.y)
            return (1.0, min(1.0, max(p.y, 0.0) / self.height * wind_scale), 1.0 - smoothstep(0.2, foot, p.y), orange)
        return color

    def limb_color(self, start: float, end: float, orange: float):
        def color(t, p):
            return (1.0, lerp(start, end, t), 0.0, orange)
        return color

    def finish(self):
        """Occlusion from the foliage's density (LOD0's cards), laid on every level."""
        lo, hi = self.lods[0].bounds()
        density = Density(lo, hi, 0.5)
        for part_name, part in self.lods[0].parts.items():
            if part_name not in ("needles", "foliage"):
                continue
            for i in range(0, len(part.positions), 6):
                quad = part.positions[i:i + 6]
                centre = sum(quad, Vector()) / len(quad)
                area = (quad[1] - quad[0]).cross(quad[2] - quad[0]).length
                density.add(centre, area * 0.45)
        for geo in self.lods:
            geo.shade(lambda pts: density.occlusion(pts))
        # The coarser levels' cards sit on the crown's outside, where the occlusion is light: darken them to LOD0's
        # mean, so a tree doesn't brighten as it steps down a level.
        def mean(geo):
            part = geo.parts.get("needles")
            return sum(c[0] for c in part.colors) / len(part.colors) if part and part.colors else None
        target = mean(self.lods[0])
        for geo in self.lods[1:]:
            current = mean(geo)
            if target and current:
                scale = min(1.0, target / current)
                for c in geo.parts["needles"].colors:
                    c[0] *= scale

    # ---- pine foliage ---------------------------------------------------------------------------------------------

    # The rendered tufts (twigs.py cell_tufts), and how often each is chosen: single branch ends, and two side by side.
    PINE_TUFTS = ("pine_tuft_0", "pine_tuft_1", "pine_tuft_2", "pine_tuft_3")
    PINE_TUFT_WEIGHTS = (3, 3, 2, 3)

    def pine_tuft(self, clump: Clump, flat: float = 0.0):
        """LOD0: the branch ends at a twig, each a rendered tuft true to size (about a third of a metre: twigs.py) on a
        card that faces the camera, so a tuft is the same bristly burst of needle brushes from every side and never
        shows an edge (a Scots pine's crown reads as many small, dense, bristly tufts with sky between them, 03); a
        clump of the old size holds several, spread through a flattish lens round it (`flat` flattens it more). On the
        pad's top, some carry a sprig of the year's shoots rising (a card turning only about the vertical): the bristly
        upper edge of a pine's plates."""
        rng = self.rng
        geo = self.lods[0]
        geo.state["pivot"] = clump.pivot
        s = clump.size
        h = horizontal(clump.axis)
        across = h.cross(UP).normalized()
        out = self.outward(clump.centre)
        g0 = self.wind(clump.centre)
        count = max(1, min(7, round(s * s * 9.0 * self.tuft_density + rng.uniform(-0.4, 0.4))))
        for k in range(count):
            a = rng.uniform(0, math.tau)
            r = math.sqrt(rng.uniform(0.0, 1.0)) * s * 0.42
            p = clump.centre + (h * math.cos(a) * 1.15 + across * math.sin(a)) * r + UP * (rng.uniform(-0.5, 0.6) * s * 0.18 * (1.0 - flat * 0.5))
            cell = rng.choices(self.PINE_TUFTS, weights=self.PINE_TUFT_WEIGHTS)[0]
            size = textures.cell_meta(cell).get("size", 0.3) * rng.uniform(1.1, 1.45)
            g = self.wind(p, True)
            rnd = rng.random()
            geo.billboard("needles", cell, p, size, rnd, (g0, g), out, 1.0, sphere=clump.sphere)
            self.boards.append((p, size, rnd, (g0, g), out, clump.sphere, clump.pivot, None, False, False))
        if clump.sphere is not None and rng.random() < 0.4:
            middle, radius, weight = clump.sphere
            if clump.centre.y > middle.y + radius * 0.35:
                cell = f"pine_brush_{rng.randrange(4)}"
                size = textures.cell_meta(cell).get("size", 0.25) * rng.uniform(1.0, 1.3)
                p = clump.centre + UP * (s * 0.12 + size * 0.35)
                geo.billboard("needles", cell, p, size, rng.random(), (g0, min(1.0, g0 + 0.3)), out, 1.0, upright=True,
                              sphere=clump.sphere)

    def birch_tuft(self, clump: Clump):
        """LOD0 for a birch: a tuft is a branchlet arching out with its strands hanging (the rendered birch atlas,
        twigs.py) and one or two curtains of strands under it, each on a card turning about the vertical toward the
        camera (pendulous twigs hang, so they read the same from every side and never show an edge), mirrored at
        random, and a branchlet's mass seen from above lying over them: a haze of fine hanging strands with sky
        through it."""
        rng = self.rng
        geo = self.lods[0]
        geo.state["pivot"] = clump.pivot
        a = horizontal(clump.axis)
        s = clump.size
        out = self.outward(clump.centre, 0.35)
        g0 = self.wind(clump.centre)
        wind = (min(1.0, g0 + 0.35), g0)
        ax = rotate(a, UP, rng.uniform(0, math.tau))
        ax = rotate(ax, ax.cross(UP).normalized(), -math.radians(rng.uniform(0, 25)))
        if rng.random() < 0.3:
            geo.centred_card("needles", "birch_rosette", clump.centre + UP * (s * 0.1), ax, ax.cross(UP).normalized(),
                             s * 0.8, s * 0.8, clump.rnd, (g0, min(1.0, g0 + 0.3)), out, sphere=clump.sphere)
        parts = [("birch_spray", clump.centre - UP * (s * 0.1), s * rng.uniform(0.9, 1.15))]
        for k in range(0 if rng.random() < 0.35 else 1):
            off = rotate(a, UP, rng.uniform(-1.2, 1.2)) * (s * rng.uniform(0.0, 0.35))
            parts.append(("birch_shoot", clump.centre + off - UP * (s * rng.uniform(0.45, 0.7)), s * rng.uniform(1.0, 1.4)))
        for cell, p, size in parts:
            rnd = rng.random()
            mirror = rng.random() < 0.5
            geo.billboard("needles", cell, p, size, rnd, wind, out, 1.0, upright=True, sphere=clump.sphere, mirror=mirror)
            self.boards.append((p, size, rnd, wind, out, clump.sphere, clump.pivot, cell, True, mirror))

    def boards_lod1(self, budget: int):
        """LOD1 for a pine or a birch: a share of LOD0's camera-facing cards (to fit `budget` triangles, two to a card),
        spread evenly through the crown, each grown so they cover what all of them did, on square cards: the same tufts
        (or strands) in the same plates with the same gaps and fuzz, so a crown doesn't change as it steps down."""
        rng = self.rng
        geo = self.lods[1]
        share = min(1.0, budget / (2.0 * max(len(self.boards), 1)))
        grow = math.sqrt(1.0 / share) * 0.85
        carry = 0.5
        for p, size, rnd, wind, out, sphere, pivot, cell, upright, mirror in self.boards:
            carry += share
            if carry < 1.0:
                continue
            carry -= 1.0
            geo.state["pivot"] = pivot
            cell = cell or rng.choices(self.PINE_TUFTS, weights=self.PINE_TUFT_WEIGHTS)[0]
            geo.billboard("needles", cell, p, size * grow, rnd, wind, out, 1.0, upright=upright, sphere=sphere,
                          square=True, mirror=mirror)

    def pine_lod1(self, budget: int = 1250, grow: float = 1.5):
        """LOD1: tufts thinned along each twig to fit `budget` foliage triangles, each kept one larger: a rosette
        lying, and one or two cards standing in it (a rosette, round, crossed with a clump), turned at random. A pine
        whose tufts are camera-facing cards gathers them instead (pine_boards_lod1)."""
        if self.boards:
            self.boards_lod1(budget)
            return
        rng = self.rng
        geo = self.lods[1]
        # Keep this share of the tufts (spread evenly along each twig), each grown so the kept ones cover the area
        # all of them did: three cards of six triangles stand for a tuft's four.
        share = min(1.0, budget / (len(self.clumps) * 6.0))
        grow = grow * math.sqrt(1.0 / (3.0 * share))
        by_group: dict = {}
        for c in self.clumps:
            by_group.setdefault(c.group, []).append(c)
        carry = 0.5
        for key in sorted(by_group):
            members = by_group[key]
            for i, c in enumerate(members):
                carry += share
                if carry < 1.0:
                    continue
                carry -= 1.0
                s = c.size * grow
                geo.state["pivot"] = c.pivot
                out = self.outward(c.centre)
                g = self.wind(c.centre)
                wind = (g * 0.8, min(1.0, g + 0.2))
                a = horizontal(c.axis)
                ax = rotate(a, UP, rng.uniform(0, math.tau))
                ax = rotate(ax, ax.cross(UP).normalized(), -math.radians(rng.uniform(6, 34)))
                geo.centred_card("needles", f"{self.cells}_rosette", c.centre, ax, ax.cross(UP).normalized(), s, s, c.rnd, wind, out, sphere=c.sphere)
                yaw = rng.uniform(0, math.pi)
                side = rotate(a.cross(UP).normalized(), UP, yaw)
                up = rotate(UP, side, rng.uniform(-0.35, 0.35))
                w = s * rng.uniform(0.7, 0.85)
                h = w * (PINE_CLUMP_SUB[3] - PINE_CLUMP_SUB[1])
                geo.card("needles", f"{self.cells}_clump", c.centre - up * (h * 0.5), up, side, h * 0.9, w * 0.95, c.rnd, wind, out,
                         sub=PINE_CLUMP_SUB, sphere=c.sphere)
                side = rotate(side, UP, math.pi / 2)
                h = w * (PINE_CLUMP_SUB[3] - PINE_CLUMP_SUB[1])
                geo.card("needles", f"{self.cells}_clump", c.centre - up * (h * 0.45), up, side, h, w, c.rnd, wind, out,
                         sub=PINE_CLUMP_SUB, sphere=c.sphere)

    def masses(self, lod: int, k: int, grow: float = 0.9):
        """LOD2 for a pine: the crown's tufts gathered into `k` masses, each a rosette lying and two clumps crossed."""
        rng = self.rng
        geo = self.lods[lod]
        geo.set_pivot(None)
        labels = self.kmeans([c.centre for c in self.clumps], k)
        groups: dict = {}
        for c, label in zip(self.clumps, labels):
            groups.setdefault(label, []).append(c)
        for key in sorted(groups):
            members = groups[key]
            centre = sum((c.centre for c in members), Vector()) / len(members)
            size = sum(c.size for c in members) / len(members)
            spread = sorted((Vector((c.centre.x - centre.x, 0, c.centre.z - centre.z)).length for c in members))
            extent = spread[int(len(spread) * 0.8)] if spread else 0.0
            tall = sorted(abs(c.centre.y - centre.y) for c in members)
            rise = tall[int(len(tall) * 0.8)] if tall else 0.0
            span = (2.0 * extent + size) * grow
            out = self.outward(centre)
            g = self.wind(centre)
            rnd = members[0].rnd
            a = horizontal(sum((c.axis for c in members), Vector()))
            geo.centred_card("needles", f"{self.cells}_rosette", centre + UP * (rise * 0.4), a, a.cross(UP).normalized(), span,
                             span, rnd, (g, min(1.0, g + 0.2)), out)
            h = max(span * (PINE_CLUMP_SUB[3] - PINE_CLUMP_SUB[1]), 2.0 * rise + size * 0.8)
            # Standing: a round rosette and a flat-topped clump, crossed.
            side = rotate(a.cross(UP).normalized(), UP, rng.uniform(-0.3, 0.3))
            geo.centred_card("needles", f"{self.cells}_rosette", centre, UP, side, h * 1.1, span, rnd, (g * 0.8, min(1.0, g + 0.2)),
                             out)
            side = rotate(side, UP, math.pi / 2)
            geo.card("needles", f"{self.cells}_clump", centre - UP * (h * 0.45), UP, side, h, span, rnd,
                     (g * 0.8, min(1.0, g + 0.2)), out, sub=PINE_CLUMP_SUB)

    def kmeans(self, points: list[Vector], k: int, iterations: int = 14) -> list[int]:
        rng = random.Random(len(points) * 31 + k)
        data = np.array([[p.x, p.y, p.z] for p in points], np.float32)
        k = min(k, len(points))
        centres = data[rng.sample(range(len(points)), k)]
        labels = np.zeros(len(points), int)
        for _ in range(iterations):
            d = ((data[:, None, :] - centres[None, :, :]) ** 2).sum(-1)
            labels = d.argmin(1)
            for j in range(k):
                members = data[labels == j]
                if len(members):
                    centres[j] = members.mean(0)
        return [int(x) for x in labels]

    def stats(self) -> dict:
        lo, hi = self.lods[0].bounds()
        return {"lods": [g.triangles for g in self.lods], "height": round(hi.y, 2),
                "spread": round(max(hi.x - lo.x, hi.z - lo.z), 2)}


# ---- trunks ------------------------------------------------------------------------------------------------------

def grow_trunk(tree: Tree, height: float, radius: float, lean: Vector, rings: int, wiggle: float = 0.12,
               bend_power: float = 1.6, flare: float = 0.55, crowd: float = 1.0) -> tuple[list[Vector], list[float]]:
    """A trunk's centre line and radii from 0.4 m under the ground to its top: leaning by `lean` (more toward the top by
    `bend_power`), wandering by `wiggle`, tapering, swelling into its root flare at the foot (`flare` of its radius).
    `crowd` over 1 gathers the rings toward the foot, where the flare and the roots need them."""
    rng = tree.rng
    phase = rng.uniform(0, 10)
    pts, radii = [], []
    for i in range(rings + 1):
        t = (i / rings) ** crowd
        y = -0.4 + (height + 0.4) * t
        sway = lean * (t ** bend_power) + Vector((math.sin(t * 3.1 + phase), 0, math.cos(t * 2.3 + phase * 1.3))) * wiggle * t
        pts.append(Vector((0.0, y, 0.0)) + sway)
        swell = radius * flare * math.exp(-max(y, 0.0) * 3.0)
        radii.append(radius * (1.0 - 0.88 * t ** 0.75) + swell + 0.012)
    return pts, radii


def bark_profile(tree: Tree, flute: float = 0.16, ridge: float = 0.035, foot: float = 1.4):
    """A trunk's cross-section, ring by ring (geom.Geo.tube's `profile`): never a perfect circle. Toward the foot it
    swells out into lobes over its main roots (`flute` of the radius, fading out by about `foot` metres up); all the
    way up it is a little oval and runs in long, shallow ridges that drift round it (the bark's plates come from its
    normal map)."""
    rng = tree.rng
    lobes = rng.randint(4, 6)
    ph = [rng.uniform(0, math.tau) for _ in range(5)]

    def profile(i, angle, p):
        y = max(p.y, 0.0)
        low = math.exp(-y / foot)
        lobe = max(0.0, math.cos(lobes * angle + ph[0] + 0.5 * math.sin(2 * angle + ph[1]))) ** 2
        ridges = math.sin(3 * angle + y * 0.7 + ph[2]) * 0.6 + math.sin(5 * angle - y * 0.45 + ph[3]) * 0.4
        oval = math.sin(2 * angle + y * 0.15 + ph[4])
        return 1.0 + flute * low * lobe + ridge * ridges + 0.035 * oval
    return profile, lobes, ph[0]


def roots(tree: Tree, radius: float, count: int, reach: tuple, lobes: int | None = None, lobe_phase: float = 0.0,
          rise: tuple = (0.3, 0.55), color=None, sides: int = 7):
    """The trunk's foot: `count` buttress roots (on the flare's lobes when given) that leave the trunk a little above
    the ground, run out along it in a hump and dive in, so the tree stands in the ground rather than on it. LOD0 and,
    simpler, LOD1."""
    rng = tree.rng
    color = color or (lambda t, p: (1.0, 0.0, 1.0, 0.0))
    for k in range(count):
        if lobes:
            # A lobe's crest is where cos(lobes * angle + phase) is 1.
            a = (math.tau * round(k * lobes / count) - lobe_phase) / lobes + rng.uniform(-0.12, 0.12)
        else:
            a = k * math.tau / count + rng.uniform(-0.4, 0.4)
        d = Vector((math.cos(a), 0.0, math.sin(a)))
        length = rng.uniform(*reach)
        y0 = rng.uniform(*rise)
        start = tree.axis_at(y0) + d * radius * 0.3
        start.y = y0
        side = Vector((-d.z, 0.0, d.x))
        bend = rng.uniform(-0.25, 0.25)
        pts = []
        steps = 7
        for i in range(steps + 1):
            f = i / steps
            q = start + d * (radius * 0.75 * min(1.0, f * 3.0) + length * f) + side * (bend * length * f * f)
            q.y = y0 * (1.0 - f) ** 1.7 - 0.22 * f ** 1.5 + 0.04 * math.sin(f * 7.0 + k)
            pts.append(q)
        r0 = radius * rng.uniform(0.42, 0.55)
        rr = [max(0.02, r0 * (1.0 - 0.85 * (i / steps) ** 0.7)) for i in range(steps + 1)]
        tree.lods[0].tube("bark", pts, rr, sides, color, cap=True)
        tree.lods[1].tube("bark", [pts[0], pts[3], pts[-1]], [rr[0], rr[3], rr[-1]], 4, color)


def trunk_lods(tree: Tree, trunk, radii, color, sides=(10, 6, 4), rings=(8, 4), material="bark", profile=None):
    n = len(trunk) - 1
    tree.lods[0].tube(material, trunk, radii, sides[0], color, profile=profile)
    tree.lods[1].tube(material, resample(trunk, rings[0]), [radii[round(i * n / (rings[0] - 1))] for i in range(rings[0])],
                      sides[1], color)
    tree.lods[2].tube(material, resample(trunk, rings[1]), [radii[round(i * n / (rings[1] - 1))] for i in range(rings[1])],
                      sides[2], color)


def crooked_path(start: Vector, direction: Vector, length: float, steps: int, rng, wander=0.2, kinks=0.3,
                 kink=(0.25, 0.6), up_curve=0.0, gravity=0.0) -> list[Vector]:
    """A Scots pine's limb: like wander_path, but now and then (`kinks`, a chance per piece) it turns sharply (`kink`
    radians), where a leader died and a side shoot took over, and the pieces shorten toward the tip."""
    points = [start.copy()]
    d = direction.normalized()
    weights = [1.0 - 0.35 * i / steps for i in range(steps)]
    total = sum(weights)
    for i in range(steps):
        axis = rotate(perpendicular(d), d, rng.uniform(0, math.tau))
        turn = rng.uniform(-wander, wander)
        if rng.random() < kinks and i > 0:
            turn = rng.choice((-1, 1)) * rng.uniform(*kink)
        d = rotate(d, axis, turn)
        bend = (up_curve - gravity) / steps
        side = d.cross(UP)
        if side.length > 1e-4:
            d = rotate(d, side.normalized(), -bend)
        points.append(points[-1] + d * (length * weights[i] / total))
    return points


def pad(tree: Tree, at: Vector, direction: Vector, radius: float, group: int, size: tuple, flat: float = 0.42,
        twig_color=None, density: float = 1.0, drop: float = 0.1, fill: float = 9.0):
    """A foliage pad at a branch's end (02, 03, 06: a Scots pine's crown is layered, flattish masses on crooked limbs
    with sky between them): the branch forks into a fan of crooked twigs spreading out and a little up, and the tufts
    sit along the outer part of each twig and at its tip, so the branch is seen running into the mass and the mass is
    open at its edge. A share (`drop`) of the tufts is left out at random, for sky holes. Every tuft shares the pad's
    round normal and occlusion (geom.Geo.card's `sphere`), so the pad shades as one lit-on-top volume."""
    rng = tree.rng
    h = horizontal(direction)
    centre = at + h * (radius * 0.35) + UP * (radius * flat * 0.2)
    sphere = (centre - UP * (radius * flat * 0.9), radius * 1.1, 0.55)
    forks = max(2, min(6, int(round(radius * 3.2 * density ** 0.5)) + rng.randint(-1, 1)))
    fan = rng.uniform(1.8, 2.6)
    spacing = 0.1 / max(density, 0.3) ** 0.5
    for j in range(forks):
        turn = (j / max(forks - 1, 1) - 0.5) * fan + rng.uniform(-0.2, 0.2)
        d = rotate(h, UP, turn)
        el = math.radians(rng.uniform(4, 26))
        d = (d * math.cos(el) + UP * math.sin(el)).normalized()
        length = radius * rng.uniform(0.7, 1.1) * (1.0 - 0.25 * abs(turn) / max(fan * 0.5, 0.1))
        twig = crooked_path(at, d, length, 3, rng, 0.2, 0.25, kink=(0.2, 0.45), up_curve=math.radians(rng.uniform(5, 25)))
        if twig_color is not None:
            tree.lods[0].tube("bark", twig, taper(len(twig), 0.012, 0.005), 3, twig_color)
        n = max(1, int(length * 0.65 / spacing))
        for k in range(n + 1):
            f = 1.0 - (k / max(n, 1)) * 0.62
            if k > 0 and rng.random() < drop:
                continue
            p, dt = point_along(twig, f)
            p = p + UP * rng.uniform(0.0, 0.06) + rotate(perpendicular(dt), dt, rng.uniform(0, math.tau)) * rng.uniform(0.0, 0.05)
            axis = (dt * 0.75 + UP * rng.uniform(0.15, 0.5)).normalized()
            scale = rng.uniform(*size) * (1.0 if k == 0 else rng.uniform(0.7, 0.95))
            tree.add_clump(Clump(p, axis, scale, group, rng.random(), sphere))
    # Tufts filling the pad between its twigs, so it reads as one mass with a ragged edge, not as single tufts.
    for k in range(int(radius * radius * fill * density)):
        a = rng.uniform(0, math.tau)
        r = radius * 0.75 * math.sqrt(rng.uniform(0.0, 1.0))
        p = centre + (h * math.cos(a) + h.cross(UP).normalized() * math.sin(a)) * r + UP * (radius * flat * rng.uniform(-0.3, 0.45))
        out = p - centre
        out.y = 0.0
        axis = ((out.normalized() if out.length > 1e-3 else h) * 0.7 + UP * rng.uniform(0.3, 0.7)).normalized()
        tree.add_clump(Clump(p, axis, rng.uniform(*size) * 0.9, group, rng.random(), sphere))
    return centre


def side_twigs(tree: Tree, limb: list[Vector], length: float, spacing: float, reach: tuple, start: float = 0.25,
               rise: tuple = (0.0, 25.0)) -> list[list[Vector]]:
    """Twigs off a limb's outer part, alternating left and right, spreading in a flattish layer."""
    rng = tree.rng
    twigs = []
    n = max(1, int(length * (1.0 - start) / spacing))
    side = rng.choice((-1, 1))
    for k in range(n):
        f = start + (1.0 - start) * (k + rng.uniform(0.2, 0.8)) / n
        p, d = point_along(limb, f)
        sd = rotate(horizontal(d), UP, side * rng.uniform(0.6, 1.2))
        el = math.radians(rng.uniform(*rise))
        sd = (sd * math.cos(el) + UP * math.sin(el)).normalized()
        sl = rng.uniform(*reach) * (1.15 - 0.5 * f)
        twigs.append(wander_path(p, sd, sl, 3, rng, 0.25, up_curve=0.25))
        side = -side
    return twigs


def tufts(tree: Tree, twig: list[Vector], spacing: float, start: float, size: tuple, group: int):
    rng = tree.rng
    tl = length_of(twig)
    n = max(1, int(tl * (1.0 - start) / spacing) + 1)
    for k in range(n):
        f = 1.0 - (k / n) * (1.0 - start)
        p, d = point_along(twig, f)
        tree.add_clump(Clump(p + UP * 0.05, d, rng.uniform(*size), group, rng.random()))


def pine(name: str, seed: int, height: float, crown_base: float, reach: float, limbs: int, fork: bool = False,
         lean_amount: float = 0.6, widths=(0.6, 0.95, 1.0, 0.8, 0.45), pads: float = 1.0) -> Tree:
    """An old Scots pine (02, 03, 06): a long clear bole, grey-brown, furrowed and fluted over its roots at the foot,
    thin and orange higher up, through an open crown of crooked limbs, each forking into a few branches that end in
    flattish, rounded pads of tufts, with sky between them. `fork` splits the leader near the top (flat-topped).
    `widths` is the crown's breadth from its base to its top; `pads` scales how full each pad is."""
    tree = Tree(name, seed, height, "pine")
    rng = tree.rng
    tree.max_reach = reach
    tree.tuft_density = 0.5
    lean = Vector((rng.uniform(-1, 1), 0, rng.uniform(-1, 1))).normalized() * lean_amount
    top = height - (1.4 if fork else 0.0)
    base_r = 0.016 * height + 0.05
    trunk, radii = grow_trunk(tree, top, base_r, lean, 30, flare=0.7, crowd=1.5)
    tree.trunk = trunk
    orange_from = height * 0.45
    bark = tree.bark_color(orange_from)
    profile, lobes, lobe_phase = bark_profile(tree)
    trunk_lods(tree, trunk, radii, bark, sides=(16, 7, 4), rings=(9, 4), profile=profile)
    if height > 4.0:
        roots(tree, base_r * 1.5, rng.randint(5, 6), (base_r * 2.5 + 0.4, base_r * 5.0 + 0.5), lobes, lobe_phase,
              color=bark)
    leaders = []
    if fork:
        for k in range(2):
            azim = k * math.pi + rng.uniform(-0.5, 0.5)
            d = (UP * 2.0 + Vector((math.cos(azim), 0, math.sin(azim)))).normalized()
            pts = crooked_path(trunk[-1], d, height - top + rng.uniform(0.2, 0.8), 4, rng, 0.15, 0.2, up_curve=0.1)
            r = taper(len(pts), radii[-1], 0.03)
            tree.lods[0].tube("bark", pts, r, 6, tree.limb_color(0.15, 0.3, 1.0), cap=True)
            leaders.append(pts)
    else:
        leaders.append([trunk[-3], trunk[-1] + UP * 0.3])
    # Dead stubs low on the bole, where the old lower limbs fell.
    for k in range(rng.randint(5, 9)):
        y = rng.uniform(2.5, crown_base * height * 0.95)
        p = tree.axis_at(y)
        azim = rng.uniform(0, math.tau)
        d = (Vector((math.cos(azim), 0, math.sin(azim))) + DOWN * rng.uniform(0.0, 0.4)).normalized()
        r0 = rng.uniform(0.02, 0.04)
        tree.lods[0].tube("bark", [p, p + d * rng.uniform(0.15, 0.5)], [r0, r0 * 0.5], 4,
                          tree.limb_color(0.05, 0.1, smoothstep(orange_from, orange_from + 0.2 * height, y)), cap=True)
    twig = tree.limb_color(0.6, 0.85, 0.45)
    group = 0
    pad_size = (0.5, 0.74)
    for i in range(limbs):
        u = min(max((i + rng.uniform(-0.35, 1.35)) / limbs, 0.0), 1.0)
        y = lerp(crown_base * height, top * 0.97, u)
        attach = tree.axis_at(y)
        azim = i * 2.39996 + rng.uniform(-0.9, 0.9)
        dir_h = Vector((math.cos(azim), 0, math.sin(azim)))
        length = reach * table(list(widths), u) * rng.uniform(0.62, 1.15)
        elevation = math.radians(lerp(rng.uniform(-8, 12), rng.uniform(28, 50), u))
        d0 = dir_h * math.cos(elevation) + UP * math.sin(elevation)
        steps = 7 if length > 1.5 else 4
        tree.pivot(attach, 0.35 + 0.65 * min(1.0, length / reach))
        pts = crooked_path(attach, d0, length, steps, rng, wander=0.22, kinks=0.28,
                           up_curve=math.radians(rng.uniform(15, 45)))
        # No thicker than half the trunk where it leaves it (high in the crown the trunk is thin).
        trunk_r = radii[min(range(len(trunk)), key=lambda j: abs(trunk[j].y - y))]
        r0 = min(0.02 + 0.017 * length, radii[0] * 0.3, trunk_r * 0.55)
        r = taper(len(pts), r0, 0.016, 0.8)
        # A collar where it leaves the trunk.
        collar = [attach - (pts[1] - attach).normalized() * 0.02] + pts
        rc = [r0 * 1.35] + r
        limb_colour = tree.limb_color(0.15, 0.55, 0.6)
        tree.lods[0].tube("bark", collar, rc, 7 if length > 1.5 else 5, limb_colour, cap=True)
        tree.lods[1].tube("bark", resample(pts, 3), [r[0], r[len(r) // 2], r[-1]], 4, limb_colour)
        # Its branches: a few forking off its outer part, crooked, rising, each to a pad of its own.
        ends = [(pts[-1], (pts[-1] - pts[-2]).normalized(), length)]
        if length > 1.2:
            for k in range(rng.randint(1, 3) if length < 2.6 else rng.randint(2, 4)):
                f = rng.uniform(0.35, 0.85)
                q, dq = point_along(pts, f)
                bd = rotate(horizontal(dq), UP, rng.choice((-1, 1)) * rng.uniform(0.5, 1.2))
                el = math.radians(rng.uniform(5, 35))
                bd = (bd * math.cos(el) + UP * math.sin(el)).normalized()
                bl = length * (1.0 - f) * rng.uniform(0.55, 0.95) + 0.3
                bp = crooked_path(q, bd, bl, 3, rng, wander=0.25, kinks=0.25, up_curve=math.radians(rng.uniform(10, 35)))
                br = taper(len(bp), min(r[0] * 0.55, 0.01 + 0.012 * bl), 0.009, 0.8)
                tree.lods[0].tube("bark", bp, br, 4, tree.limb_color(0.3, 0.7, 0.55), cap=True)
                if bl > 1.0:
                    tree.lods[1].tube("bark", [bp[0], bp[-1]], [br[0], br[-1]], 3, tree.limb_color(0.3, 0.7, 0.55))
                ends.append((bp[-1], (bp[-1] - bp[-2]).normalized(), bl))
        for end, d_end, l_end in ends:
            radius = min(1.45, 0.45 + 0.32 * l_end) * rng.uniform(0.85, 1.15)
            pad(tree, end, d_end, radius, group, pad_size, twig_color=twig, density=pads, fill=4.0)
            group += 1
    for pts in leaders:
        tree.pivot(pts[0], 0.25)
        pad(tree, pts[-1], UP, 0.7, group, pad_size, flat=0.7, twig_color=twig, density=pads, fill=4.0)
        group += 1
    tree.pivot(None)
    for c in tree.clumps:
        tree.pine_tuft(c)
    tree.pine_lod1(3400, 1.7)
    tree.masses(2, 20, 1.02)
    tree.finish()
    return tree


def pine_young(name: str, seed: int, height: float) -> Tree:
    """A young Scots pine: conical and full, a whorl of ascending branches each year from about 1.5 m, tufts along
    their outer parts and on short side shoots, a tuft at the leader."""
    tree = Tree(name, seed, height, "pine")
    rng = tree.rng
    tree.max_reach = 2.2
    lean = Vector((rng.uniform(-1, 1), 0, rng.uniform(-1, 1))).normalized() * 0.25
    base_r = 0.018 * height + 0.05
    trunk, radii = grow_trunk(tree, height, base_r, lean, 16, wiggle=0.08, flare=0.5, crowd=1.3)
    tree.trunk = trunk
    bark = tree.bark_color(height * 0.35, foot=1.4)
    profile, lobes, lobe_phase = bark_profile(tree, flute=0.12, foot=0.8)
    trunk_lods(tree, trunk, radii, bark, sides=(11, 5, 4), rings=(5, 3), profile=profile)
    roots(tree, base_r * 1.4, 4, (0.35, 0.6), lobes, lobe_phase, rise=(0.15, 0.3), color=bark, sides=5)
    y = 1.4
    group = 0
    while y < height - 0.45:
        u = (y - 1.4) / (height - 1.4)
        count = rng.randint(4, 5)
        offset = rng.uniform(0, math.tau)
        for k in range(count):
            azim = offset + k * math.tau / count + rng.uniform(-0.45, 0.45)
            dir_h = Vector((math.cos(azim), 0, math.sin(azim)))
            length = (2.0 * (1.0 - u) ** 0.85 + 0.35) * rng.uniform(0.78, 1.15)
            el = math.radians(lerp(20, 50, u) + rng.uniform(-8, 8))
            d0 = dir_h * math.cos(el) + UP * math.sin(el)
            tree.pivot(tree.axis_at(y), 0.4 + 0.6 * min(1.0, length / 2.2))
            pts = wander_path(tree.axis_at(y), d0, length, 4, rng, 0.15, up_curve=0.3)
            r = taper(len(pts), 0.02 + 0.012 * length, 0.01)
            tree.lods[0].tube("bark", pts, r, 4, tree.limb_color(0.2, 0.7, 0.8))
            if length > 1.0:
                tree.lods[1].tube("bark", [pts[0], pts[-1]], [r[0], r[-1]], 3, tree.limb_color(0.2, 0.7, 0.8))
            tufts(tree, pts, 0.22, 0.25, (0.5, 0.66), group)
            if length > 0.9:
                for tw in side_twigs(tree, pts, length, 0.3, (0.25, 0.45), start=0.3, rise=(5, 30)):
                    tufts(tree, tw, 0.22, 0.4, (0.42, 0.55), group)
            group += 1
        y += rng.uniform(0.42, 0.62) * (1.0 - 0.3 * u)
    tree.pivot(None)
    tufts(tree, [trunk[-4], trunk[-1] + UP * 0.35], 0.2, 0.0, (0.5, 0.6), group)
    assign_spheres(tree.clumps, 0.42, 0.3)
    for c in tree.clumps:
        tree.pine_tuft(c)
    tree.pine_lod1(1080, 1.45)
    tree_cone(tree, "pine_clump", 6, 7, PINE_CLUMP_SUB)
    tree.finish()
    return tree


def pine_bent(name: str, seed: int, height: float) -> Tree:
    """A skerry pine bent by the wind: the trunk leans and bows to leeward (+X), its limbs reach out long and low on
    that side and stay short to windward, the crown flat and flagged."""
    tree = Tree(name, seed, height, "pine")
    rng = tree.rng
    tree.max_reach = 3.0
    lee = Vector((1.0, 0.0, rng.uniform(-0.2, 0.2))).normalized()
    pts, radii = [], []
    p = Vector((0.0, -0.4, 0.0))
    total = height * 1.25
    rings = 12
    for i in range(rings + 1):
        t = i / rings
        pts.append(p.copy())
        radii.append(0.2 * (1.0 - 0.8 * t ** 0.8) + 0.1 * math.exp(-max(p.y, 0.0) * 3.0) + 0.015)
        angle = math.radians(lerp(8, 40, t ** 0.8) + rng.uniform(-4, 4))
        d = (UP * math.cos(angle) + lee * math.sin(angle) + Vector((0, 0, rng.uniform(-0.08, 0.08)))).normalized()
        p = p + d * (total / rings)
    tree.trunk = pts
    tree.height = pts[-1].y
    bark = tree.bark_color(tree.height * 0.3, foot=1.4)
    profile, lobes, lobe_phase = bark_profile(tree, flute=0.18, foot=0.7)
    trunk_lods(tree, pts, radii, bark, sides=(11, 5, 4), rings=(6, 4), profile=profile)
    roots(tree, 0.3, 4, (0.5, 0.9), lobes, lobe_phase, rise=(0.15, 0.3), color=bark, sides=5)
    group = 0
    limbs = []
    for i in range(12):
        u = (i + rng.uniform(0.1, 0.9)) / 12
        p0, dt = point_along(pts, lerp(0.4, 1.0, u))
        to_lee = rng.random() < 0.78
        azim_base = math.atan2(lee.z, lee.x)
        azim = azim_base + rng.uniform(-1.2, 1.2) if to_lee else azim_base + math.pi + rng.uniform(-1.2, 1.2)
        dir_h = Vector((math.cos(azim), 0, math.sin(azim)))
        length = (rng.uniform(1.6, 3.1) if to_lee else rng.uniform(0.5, 1.1)) * (1.0 - 0.35 * u)
        el = math.radians(rng.uniform(-8, 14))
        tree.pivot(p0, 0.35 + 0.65 * min(1.0, length / 3.0))
        lp = wander_path(p0, dir_h * math.cos(el) + UP * math.sin(el), length, 4, rng, 0.24,
                         up_curve=math.radians(rng.uniform(5, 25)))
        r = taper(len(lp), 0.03 + 0.018 * length, 0.014)
        tree.lods[0].tube("bark", lp, r, 5, tree.limb_color(0.15, 0.6, 1.0), cap=True)
        tree.lods[1].tube("bark", [lp[0], lp[len(lp) // 2], lp[-1]], [r[0], r[len(r) // 2], r[-1]], 3,
                          tree.limb_color(0.15, 0.6, 1.0))
        limbs.append((lp, length))
    limbs.append((pts[-4:], 1.2))
    for lp, length in limbs:
        tree.pivot(lp[0], 0.35 + 0.65 * min(1.0, length / 3.0) if length != 1.2 else 0.2)
        for tw in side_twigs(tree, lp, length, 0.32, (0.4, 0.85), rise=(-5, 15)) if length > 0.8 else []:
            tree.lods[0].tube("bark", tw, taper(len(tw), 0.016, 0.007), 3, tree.limb_color(0.4, 0.7, 1.0))
            tufts(tree, tw, 0.22, 0.3, (0.55, 0.75), group)
            group += 1
        tufts(tree, lp, 0.24, 0.35, (0.6, 0.8), group)
        group += 1
    tree.pivot(None)
    assign_spheres(tree.clumps, 0.45, 0.35)
    for c in tree.clumps:
        tree.pine_tuft(c, flat=0.55)
    tree.pine_lod1(520, 1.5)
    tree.masses(2, 12)
    tree.finish()
    return tree


def snag(name: str, seed: int, height: float) -> Tree:
    """A dead pine: a silver-grey trunk with its top snapped off, stubs where its limbs broke, and a few dead limbs
    still holding on up high."""
    tree = Tree(name, seed, height, None)
    rng = tree.rng
    lean = Vector((rng.uniform(-1, 1), 0, rng.uniform(-1, 1))).normalized() * 0.5
    trunk, radii = grow_trunk(tree, height, 0.24, lean, 14, wiggle=0.1)
    radii = [r + 0.04 * (1 - i / 14) for i, r in enumerate(radii)]
    tree.trunk = trunk
    dead = lambda t, p: (1.0, min(0.15, max(p.y, 0.0) / height * 0.15), 0.5, 1.0)  # noqa: E731
    tree.lods[0].tube("deadwood", trunk, radii, 9, dead, jagged=0.35, rng=rng)
    tree.lods[1].tube("deadwood", resample(trunk, 6), [radii[round(i * 14 / 5)] for i in range(6)], 6, dead)
    tree.lods[2].tube("deadwood", resample(trunk, 3), [radii[0], radii[7], radii[14]], 4, dead)
    # A jagged cap where it snapped.
    top = trunk[-1]
    for k in range(5):
        a = k * math.tau / 5 + rng.uniform(-0.3, 0.3)
        d = Vector((math.cos(a), 0, math.sin(a)))
        tip = top + d * radii[-1] * 0.3 + UP * rng.uniform(0.15, 0.6)
        q0 = top + d * radii[-1]
        q1 = top + rotate(d, UP, 1.2) * radii[-1]
        tree.lods[0].part("deadwood").triangle((q0, q1, tip), ((0, 0), (0.3, 0), (0.15, 0.4)), (d, d, d),
                                              ((1, 0.15, 0.5, 1),) * 3)
    for k in range(rng.randint(16, 22)):
        y = rng.uniform(height * 0.2, height * 0.95)
        p = tree.axis_at(y)
        azim = rng.uniform(0, math.tau)
        d = (Vector((math.cos(azim), 0, math.sin(azim))) + UP * rng.uniform(-0.45, 0.25)).normalized()
        r0 = rng.uniform(0.025, 0.05)
        tree.lods[0].tube("deadwood", [p, p + d * rng.uniform(0.12, 0.55)], [r0, r0 * 0.45], 4, dead, cap=True)
    for k in range(rng.randint(3, 5)):
        y = rng.uniform(height * 0.55, height * 0.92)
        p = tree.axis_at(y)
        azim = rng.uniform(0, math.tau)
        d = (Vector((math.cos(azim), 0, math.sin(azim))) + UP * rng.uniform(-0.2, 0.4)).normalized()
        lp = wander_path(p, d, rng.uniform(1.0, 2.3), 4, rng, 0.3, up_curve=0.2)
        r = taper(len(lp), 0.05, 0.015)
        limb = lambda t, q: (1.0, 0.2 + 0.2 * t, 0.5, 1.0)  # noqa: E731
        tree.lods[0].tube("deadwood", lp, r, 5, limb, cap=True)
        tree.lods[1].tube("deadwood", [lp[0], lp[-1]], [r[0], r[-1]], 3, limb)
        if k < 2:
            tree.lods[2].tube("deadwood", [lp[0], lp[-1]], [r[0] * 1.3, r[-1] * 1.5], 3, limb)
        for j in range(rng.randint(2, 4)):
            q, dq = point_along(lp, rng.uniform(0.3, 0.9))
            sd = rotate(dq, UP, rng.choice((-1, 1)) * rng.uniform(0.5, 1.2))
            tree.lods[0].tube("deadwood", [q, q + sd * rng.uniform(0.2, 0.5)], [0.015, 0.006], 3,
                              lambda t, q: (1.0, 0.4, 0.5, 1.0))
    # No foliage to shade it: a little darker low down.
    for geo in tree.lods:
        geo.shade(lambda pts: 0.55 + 0.45 * np.clip(pts[:, 1] / height, 0.0, 1.0))
    return tree


# ---- Norway spruce -----------------------------------------------------------------------------------------------

def spruce(name: str, seed: int, height: float, lowest: float, reach: float, droop: float = 1.0,
           comb: bool = True) -> Tree:
    """A Norway spruce: a straight trunk to a spire, whorls of branches all the way down that leave the trunk level
    or a little below, sag, and turn up at their tips, with twigs hanging from them (the comb form) in its lower and
    middle crown; dense enough that the trunk shows only near the ground."""
    tree = Tree(name, seed, height, "spruce")
    rng = tree.rng
    tree.max_reach = reach
    lean = Vector((rng.uniform(-1, 1), 0, rng.uniform(-1, 1))).normalized() * 0.18
    base_r = 0.013 * height + 0.04
    rings = 22
    trunk, radii = grow_trunk(tree, height, base_r, lean, rings, wiggle=0.05, bend_power=1.2, flare=0.6, crowd=1.4)
    tree.trunk = trunk
    bark = tree.bark_color(None, 0.12, foot=1.8)
    profile, lobes, lobe_phase = bark_profile(tree, flute=0.2, ridge=0.025, foot=0.9)
    tree.lods[0].tube("bark", trunk, radii, 12 if height > 6.0 else 8, bark, profile=profile)
    tree.lods[1].tube("bark", resample(trunk, 6), [radii[round(i * rings / 5)] for i in range(6)], 5, bark)
    if height > 6.0:
        # A spruce's roots spread out flat and shallow.
        roots(tree, base_r * 1.5, rng.randint(5, 7), (base_r * 3.0 + 0.4, base_r * 6.0 + 0.6), lobes, lobe_phase,
              rise=(0.12, 0.26), color=bark)
    tree.lods[2].tube("bark", [trunk[0], tree.axis_at(lowest + 1.0)], [radii[0], radii[1]], 4, bark)
    y = lowest
    branches = []
    while y < height - 0.4:
        u = (y - lowest) / (height - lowest)
        spacing = lerp(0.5, 0.3, u) * rng.uniform(0.8, 1.2)
        count = rng.randint(4, 6)
        offset = rng.uniform(0, math.tau)
        whorl = [(y, offset + k * math.tau / count + rng.uniform(-0.45, 0.45), 1.0) for k in range(count)
                 if rng.random() > 0.08]
        for j in range(rng.randint(1, 3)):
            whorl.append((y + spacing * rng.uniform(0.25, 0.75), rng.uniform(0, math.tau), rng.uniform(0.45, 0.7)))
        for by, azim, scale in whorl:
            bu = (by - lowest) / (height - lowest)
            # A narrow spire: the top fifth's branches stay short.
            length = (reach * (1.0 - bu) ** 1.05 * (1.0 - 0.45 * smoothstep(0.72, 0.95, bu)) + 0.25) \
                * rng.uniform(0.72, 1.15) * scale
            if bu < 0.06:
                length *= 0.85
            branches.append((by, azim, length, bu))
        y += spacing
    for by, azim, length, bu in branches:
        dir_h = Vector((math.cos(azim), 0, math.sin(azim)))
        start = tree.axis_at(by)
        tree.pivot(start, 0.3 + 0.7 * min(1.0, length / reach))
        # Drooping skirts: low and middle branches leave the trunk level or a little down, sag, and turn up at the tip.
        e0 = math.radians(lerp(-24, 22, bu ** 0.8) + rng.uniform(-8, 8))
        sag = droop * lerp(0.6, 0.12, bu) * rng.uniform(0.75, 1.3)
        upturn = lerp(0.42, 0.14, bu) * rng.uniform(0.7, 1.2)
        steps = 5 if length > 1.2 else 3
        pts = []
        for i in range(steps + 1):
            s = i / steps
            off = length * (math.tan(e0) * s - sag * s * s + upturn * s ** 4)
            lateral = rotate(dir_h, UP, math.pi / 2) * (math.sin(s * 3.0 + azim) * 0.06 * length)
            q = start + dir_h * (length * s) + UP * off + lateral
            # The lowest skirts sweep down to the ground, not into it.
            q.y = max(q.y, min(start.y, 0.35 + 0.25 * s))
            pts.append(q)
        if length > 1.5:
            tree.lods[0].tube("bark", resample(pts, 3), taper(3, 0.012 + 0.01 * length, 0.006), 3,
                              tree.limb_color(0.15, 0.6, 0.0))
        # The branch shades as one mass: lit on its top, dark under it.
        mid = pts[len(pts) // 2]
        sphere = (mid - UP * (0.3 * length + 0.25), 0.6 * length + 0.4, 0.38)
        spruce_branch_cards(tree, pts, length, bu, comb, sphere)
        tree.add_clump(Clump(sum(pts, Vector()) / len(pts), dir_h, length, int(by * 10), rng.random()))
        # LOD1: one dense clump card lying along the branch, and a hanging one under the long ones.
        chord = pts[-1] - pts[0]
        axis = chord.normalized()
        side = rotate(axis.cross(UP).normalized(), axis, rng.uniform(-0.3, 0.3))
        out = tree.outward(pts[len(pts) // 2])
        g = tree.wind(pts[-1])
        span = length * 1.05 + 0.4
        tree.lods[1].card("needles", "spruce_clump", pts[0] - axis * 0.1 - UP * 0.05, axis, side, span, span * 0.9,
                          rng.random(), (g * 0.6, g), out, sphere=sphere)
        if comb and length > 1.0 and bu < 0.8 and rng.random() < 0.75:
            mid = pts[len(pts) // 2]
            hang = lerp(0.8, 0.5, bu)
            tree.lods[1].card("needles", "spruce_curtain", mid - UP * hang, UP, horizontal(chord), hang * 1.05, length,
                              rng.random(), (g * 0.6, g), out, sphere=sphere)
        elif length > 0.8 and rng.random() < 0.5:
            side2 = rotate(side, axis, 1.3)
            tree.lods[1].card("needles", "spruce_frond", pts[0], axis, side2, span * 0.85, span * 0.85, rng.random(),
                              (g * 0.6, g), out, sphere=sphere)
    tree.pivot(None)
    # The spire: a few fronds standing up round the leader.
    tip = trunk[-1]
    for k in range(4):
        a = k * math.tau / 4 + rng.uniform(-0.3, 0.3)
        d = (UP * 3.0 + Vector((math.cos(a), 0, math.sin(a)))).normalized()
        side = Vector((-math.sin(a), 0, math.cos(a)))
        for lod, size in ((0, 0.75), (1, 0.95)):
            if lod == 1 and k % 2:
                continue
            tree.lods[lod].card("needles", "spruce_frond", tip - UP * 0.65, d, side, size + 0.2, size * 0.8, rng.random(),
                                (0.5, 0.8), tree.outward(tip, 1.0))
    tree_cone(tree, "spruce_clump", 8, 8, (0.0, 0.0, 1.0, 1.0))
    tree.finish()
    return tree


def spruce_branch_cards(tree: Tree, pts: list[Vector], length: float, bu: float, comb: bool, sphere=None):
    """LOD0 fronds along a spruce branch, segment by segment: one lying along it, one rolled up across it for body,
    and on alternate segments of the long branches in the lower and middle crown, twigs hanging beneath (comb)."""
    rng = tree.rng
    geo = tree.lods[0]
    step = 0.34
    f = 0.06 if length > 0.8 else 0.0
    n = 0
    while f < 1.0:
        p, d = point_along(pts, f)
        frond_len = rng.uniform(0.7, 0.9) * (0.85 if length < 0.8 else 1.0)
        side = rotate(d.cross(UP).normalized(), d, rng.uniform(-0.3, 0.3))
        out = tree.outward(p)
        g = tree.wind(p)
        wind = (g, min(1.0, g + 0.2))
        geo.card("needles", "spruce_frond", p - d * 0.08, d, side, frond_len, frond_len * 0.95, rng.random(), wind, out,
                 sphere=sphere)
        side2 = rotate(side, d, rng.choice((-1, 1)) * rng.uniform(0.8, 1.3))
        geo.card("needles", "spruce_frond", p, rotate(d, side2.cross(d).normalized(), 0.0), side2, frond_len * 0.85,
                 frond_len * 0.8, rng.random(), wind, out, sphere=sphere)
        if comb and length > 0.9 and bu < 0.85 and f > 0.15 and n % 2 == 0 and p.y > 1.0:
            # Twigs hanging under it (the comb form): a curtain that turns about the vertical toward the camera, so
            # the skirts read from every side rather than vanishing edge-on.
            width = step * rng.uniform(1.6, 2.1) * (1.15 - 0.3 * f)
            centre = p + horizontal(d) * (step * 0.5) - UP * (width * 0.33)
            geo.billboard("needles", "spruce_curtain", centre, width, rng.random(), (min(1.0, g + 0.25), g), out, 0.6,
                          upright=True, sphere=sphere)
        f += step / max(length, 0.3)
        n += 1


def tree_cone(tree: Tree, cell: str, tiers: int, sides: int, sub):
    """LOD2 for a conical tree: its crown as `tiers` overlapping ragged cones, each face a clump card cut to a
    triangle (apex at the top of the cell), sized to LOD0's own envelope at that height, and two crossed cards
    through the whole crown for the side view."""
    from textures import uv_rect
    rng = tree.rng
    geo = tree.lods[2]
    part0 = tree.lods[0].parts.get("needles")
    if not part0:
        return
    data = np.array([[p.x, p.y, p.z] for p in part0.positions], np.float32)
    base_y = float(np.percentile(data[:, 1], 1.0))
    top_y = float(data[:, 1].max())
    u0, v0, u1, v1 = uv_rect(cell)
    cu0, cu1 = u0 + (u1 - u0) * sub[0], u0 + (u1 - u0) * sub[2]
    cv0, cv1 = v0 + (v1 - v0) * sub[1], v0 + (v1 - v0) * sub[3]

    def reach_at(y0, y1):
        centre = tree.axis_at((y0 + y1) * 0.5)
        band = data[(data[:, 1] >= y0) & (data[:, 1] <= y1)]
        if len(band) == 0:
            return 0.3
        d = np.sqrt((band[:, 0] - centre.x) ** 2 + (band[:, 2] - centre.z) ** 2)
        return float(np.percentile(d, 90))

    tier_h = (top_y - base_y) / tiers
    part = geo.part("needles")
    for j in range(tiers):
        y_lo = base_y + j * tier_h - tier_h * 0.35
        y_hi = base_y + (j + 1) * tier_h
        apex_y = y_hi + tier_h * (0.55 if j == tiers - 1 else 0.3)
        r = reach_at(y_lo, y_lo + tier_h * 0.8)
        centre = tree.axis_at(y_lo)
        apex = tree.axis_at(apex_y)
        apex.y = apex_y
        offset = rng.uniform(0, math.tau)
        ring = []
        for k in range(sides):
            a = offset + k * math.tau / sides
            rr = r * rng.uniform(0.88, 1.1)
            ring.append(centre + Vector((math.cos(a) * rr, -rng.uniform(0.0, 0.25) * tier_h, math.sin(a) * rr)))
        for k in range(sides):
            a, b = ring[k], ring[(k + 1) % sides]
            out = ((a + b) * 0.5 - centre)
            out.y = 0
            out = (out.normalized() * 0.8 + UP * 0.6).normalized()
            g = min(1.0, 0.4 + 0.5 * r / max(tree.max_reach, 0.1))
            rnd = rng.random()
            part.triangle((a, b, apex), ((cu0, cv0), (cu1, cv0), ((cu0 + cu1) * 0.5, cv1)),
                          (out, out, (UP + out).normalized()), ((1, g, rnd, 1), (1, g, rnd, 1), (1, 0.3, rnd, 1)))
    width = reach_at(base_y, base_y + (top_y - base_y) * 0.35) * 2.0
    for turn in (0.0, math.pi / 2):
        side = rotate(Vector((1, 0, 0)), UP, turn + rng.uniform(0, 0.5))
        base = tree.axis_at(base_y)
        base.y = base_y - tier_h * 0.2
        geo.card("needles", cell, base, UP, side, top_y - base.y + 0.3, width, rng.random(), (0.3, 0.9), None, sub=sub)


# ---- birch ------------------------------------------------------------------------------------------------------

def birch(name: str, seed: int, height: float, crown_base: float, reach: float, limbs: int, lean_amount: float = 0.5,
          widths=(0.65, 1.0, 0.95, 0.7, 0.35)) -> Tree:
    """A silver birch at a stand's edge: a slim white trunk, black and fissured at its foot, a little curved; a light,
    narrow-oval crown of limbs that rise steeply and arch over at their ends, hung with fine twigs of small leaves
    (the birch atlas), open enough to see the sky through. The bark's vertex alpha is how dark it is (the black
    base 1, the white bark 0, the thin twigs between); the forest's birch bark (scripts/nordic/forest.gd) reads it."""
    tree = Tree(name, seed, height, "birch")
    rng = tree.rng
    tree.max_reach = reach
    lean = Vector((rng.uniform(-1, 1), 0, rng.uniform(-1, 1))).normalized() * lean_amount
    base_r = 0.011 * height + 0.04
    trunk, radii = grow_trunk(tree, height, base_r, lean, 22, wiggle=0.16, bend_power=1.3, flare=0.6, crowd=1.4)
    tree.trunk = trunk
    dark_to = rng.uniform(1.3, 2.3)

    def bark(t, p):
        return (1.0, min(1.0, max(p.y, 0.0) / height * 0.15), 1.0 - smoothstep(0.1, 1.6, p.y), 1.0 - smoothstep(-0.2, dark_to, p.y))

    profile, lobes, lobe_phase = bark_profile(tree, flute=0.14, ridge=0.02, foot=0.7)
    trunk_lods(tree, trunk, radii, bark, sides=(12, 6, 4), rings=(6, 4), profile=profile)
    roots(tree, base_r * 1.4, 4, (0.4, 0.75), lobes, lobe_phase, rise=(0.15, 0.3), color=bark, sides=5)
    limb_records = [([trunk[-3], trunk[-1] + UP * 0.25], 0.8)]
    for i in range(limbs):
        u = min(max((i + rng.uniform(-0.3, 1.3)) / limbs, 0.0), 1.0)
        y = lerp(crown_base * height, height * 0.94, u)
        attach = tree.axis_at(y)
        azim = i * 2.39996 + rng.uniform(-0.8, 0.8)
        dir_h = Vector((math.cos(azim), 0, math.sin(azim)))
        length = reach * table(list(widths), u) * rng.uniform(0.7, 1.12)
        elevation = math.radians(rng.uniform(22, 46))
        d0 = dir_h * math.cos(elevation) + UP * math.sin(elevation)
        tree.pivot(attach, 0.45 + 0.55 * min(1.0, length / reach))
        pts = wander_path(attach, d0, length, 5, rng, wander=0.18, gravity=math.radians(rng.uniform(30, 60)))
        r = taper(len(pts), 0.02 + 0.016 * length, 0.008, 0.9)
        # Its limbs white like the trunk, greying toward their tips.
        tree.lods[0].tube("bark", pts, r, 5, tree.limb_color(0.15, 0.6, 0.12), cap=True)
        if length > 1.2:
            tree.lods[1].tube("bark", resample(pts, 3), [r[0], r[len(r) // 2], r[-1]], 3, tree.limb_color(0.15, 0.6, 0.12))
        limb_records.append((pts, length))
    group = 0
    for pts, length in limb_records:
        tree.pivot(pts[0], 0.45 + 0.55 * min(1.0, length / reach) if length != 0.8 else 0.25)
        twigs = side_twigs(tree, pts, length, 0.38, (0.35, 0.8), start=0.25, rise=(-45.0, 0.0)) if length > 0.9 else []
        for tw in twigs:
            tree.lods[0].tube("bark", tw, taper(len(tw), 0.009, 0.004), 3, tree.limb_color(0.5, 0.9, 0.4))
            tufts(tree, tw, 0.34, 0.3, (0.45, 0.7), group)
            group += 1
        tufts(tree, pts, 0.36, 0.45 if length > 0.9 else 0.0, (0.5, 0.75), group)
        group += 1
    tree.pivot(None)
    assign_spheres(tree.clumps, 0.4, 0.35)
    for c in tree.clumps:
        tree.birch_tuft(c)
    tree.pine_lod1(1300, 1.45)
    tree.masses(2, 16)
    tree.finish()
    return tree


# ---- the set -----------------------------------------------------------------------------------------------------

TREES = {
    "pine_old_a": lambda: pine("pine_old_a", 101, 17.5, 0.4, 3.8, 20, fork=False, lean_amount=0.7,
                               widths=(0.5, 0.85, 1.0, 0.85, 0.45)),
    "pine_old_b": lambda: pine("pine_old_b", 202, 16.5, 0.38, 4.0, 19, fork=True, lean_amount=0.5,
                               widths=(0.65, 0.9, 1.0, 0.95, 0.7)),
    "pine_young": lambda: pine_young("pine_young", 303, 7.2),
    "pine_bent": lambda: pine_bent("pine_bent", 404, 5.0),
    "spruce_tall_a": lambda: spruce("spruce_tall_a", 505, 20.5, 1.0, 3.0, droop=1.0),
    "spruce_tall_b": lambda: spruce("spruce_tall_b", 606, 19.0, 2.2, 2.8, droop=1.2),
    "spruce_mid": lambda: spruce("spruce_mid", 707, 10.5, 0.6, 2.1, droop=0.9),
    "spruce_small": lambda: spruce("spruce_small", 808, 3.2, 0.15, 1.0, droop=0.5, comb=False),
    "snag": lambda: snag("snag", 909, 10.5),
    # A skerry Scots pine in its prime (02, 03, 06): a shorter bole under a broad, flat-topped umbrella of a crown.
    "pine_broad": lambda: pine("pine_broad", 1010, 12.0, 0.52, 5.4, 22, fork=True, lean_amount=0.8,
                               widths=(0.8, 1.0, 1.05, 1.0, 0.9)),
    # A low rounded pine shrub, a mound of tufts from near the ground: what fills the rock between the trees.
    "pine_mound": lambda: pine("pine_mound", 1111, 2.6, 0.08, 1.7, 22, fork=True, lean_amount=0.15,
                               widths=(0.85, 1.0, 1.0, 0.8, 0.5)),
    # Silver birch at the stands' edges (02, 04): pale trunks under a lighter, finer canopy among the pines.
    "birch_a": lambda: birch("birch_a", 1212, 11.0, 0.36, 4.6, 26, lean_amount=0.45),
    "birch_b": lambda: birch("birch_b", 1313, 8.0, 0.3, 3.4, 22, lean_amount=0.8,
                             widths=(0.8, 1.0, 0.9, 0.6, 0.3)),
}
