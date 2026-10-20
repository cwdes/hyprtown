"""The owner's home's antiquities and desk things (2026-10-08): two amphorae (black gloss and terracotta since
2026-10-10), a celestial globe's stand, and the desk set seen from the desk chair (a leather mat, a notebook, a fountain pen, an inkwell, a mug, a letter opener). Procedural, our own: no
downloads. The marble bust is the Poly Haven scan (assets/external/polyhaven/models/marble_bust_01, CC0), placed by
scripts/nordic/interiors/home_wing.gd; the procedural bronze figure, stone heads,
torso and bust were taken out (they read badly, 2026-10-08). Each prop's front faces -Z, its origin at the centre of its
footprint on the floor (or the tabletop it stands on).
"""
from __future__ import annotations

import math
import random

from mathutils import Matrix

from nordic_kit import Kit, v3
from shapes import at, lathe, torus, tube

TERRACOTTA = "nordic_terracotta"
STEEL = "nordic_steel_black"
BRASS = "nordic_brass"
LEATHER = "nordic_leather"
PAPER = "nordic_paper"
STONEWARE = "nordic_stoneware"
RESIN = "nordic_steel_black"
SOOT = "nordic_soot"
WALNUT = "nordic_walnut"


GLAZE = "nordic_black_glaze"


def _spline(points, per=6):
    """A Catmull-Rom curve through (r, y) points, `per` steps between each pair: a profile without facets."""
    out = []
    pts = [points[0]] + list(points) + [points[-1]]
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        for k in range(per):
            t = k / per
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3) for j in range(2)))
    out.append(points[-1])
    return out


def _banded(kit: Kit, p, profile, bands, sides, matrix=None):
    """Lathes a profile (bottom to top) in bands of material: `bands` [(y_top, material), ...], the last running to
    the profile's end; each cut ring is shared by the bands either side of it, so the form stays whole."""
    pieces, current = [], [profile[0]]
    k = 0
    for i in range(1, len(profile)):
        (r0, y0), (r1, y1) = profile[i - 1], profile[i]
        while k < len(bands) - 1 and y0 < bands[k][0] <= y1 and y1 > y0:
            t = (bands[k][0] - y0) / (y1 - y0)
            cut = (r0 + (r1 - r0) * t, bands[k][0])
            current.append(cut)
            pieces.append((current, bands[k][1]))
            current = [cut]
            k += 1
        current.append(profile[i])
    pieces.append((current, bands[k][1]))
    for points, material in pieces:
        if len(points) >= 2:
            lathe(kit, p, points, material, sides=sides, matrix=matrix, crease=55.0)


def amphora(kit: Kit, scale=1.0, belly=0.44, neck=0.065, seed=1):
    """A neck-amphora after the Attic black-gloss ones: a turned foot, a full belly, a tall neck flaring to a rolled
    lip, two round handles from the shoulder to the neck, all in black gloss but the belly's terracotta panel and a
    reserved line below it. Smooth (a spline profile, 48 sides). About 0.8 m at scale 1."""
    p = "Amphora"
    s = scale
    outer = [(0.0, 0.0), (0.078, 0.0), (0.08, 0.014), (0.064, 0.03), (0.048, 0.052), (0.05, 0.07), (0.095, 0.13),
             (0.15, 0.24), (0.182, belly - 0.08), (0.19, belly), (0.178, belly + 0.09), (0.142, 0.585), (0.094, 0.632),
             (neck + 0.004, 0.66), (neck, 0.71), (neck + 0.004, 0.75), (0.082, 0.778), (0.09, 0.792), (0.086, 0.806)]
    profile = _spline(outer[1:], 2)
    profile = [outer[0]] + profile + [(0.07, 0.807), (neck - 0.008, 0.79), (neck - 0.01, 0.72), (0.0, 0.7)]
    profile = [(r * s, y * s) for r, y in profile]
    bands = [(0.058 * s, GLAZE), (0.2 * s, TERRACOTTA), (0.232 * s, GLAZE), (0.24 * s, TERRACOTTA), (0.262 * s, GLAZE),
             (0.565 * s, TERRACOTTA), (9.0, GLAZE)]
    _banded(kit, p, profile, bands, 36)
    for sx in (-1, 1):
        # A round handle: a cubic Bezier from the shoulder, up and out, over to the neck below the lip.
        b = [(0.15, 0.57), (0.215, 0.62), (0.2, 0.75), (neck + 0.004, 0.735)]
        n = 20
        pts, rad = [], []
        for i in range(n + 1):
            t = i / n
            u = 1 - t
            x = u ** 3 * b[0][0] + 3 * u * u * t * b[1][0] + 3 * u * t * t * b[2][0] + t ** 3 * b[3][0]
            y = u ** 3 * b[0][1] + 3 * u * u * t * b[1][1] + 3 * u * t * t * b[2][1] + t ** 3 * b[3][1]
            pts.append((sx * x * s, y * s, 0.0))
            rad.append((0.012 + 0.003 * math.sin(math.pi * t)) * s)
        tube(kit, p, pts, 0.013 * s, GLAZE, sides=12, radii=rad)
    kit.collide((-0.2 * s, 0.0, -0.2 * s), (0.2 * s, 0.81 * s, 0.2 * s))


def amphora_small(kit: Kit):
    """Its smaller companion: lower in the belly, a shorter neck."""
    amphora(kit, scale=0.66, belly=0.38, neck=0.06, seed=4)


def celestial_globe(kit: Kit):
    """A floor-standing celestial globe's stand (the sphere is drawn in Godot with its painted sky, scripts/nordic/
    interiors/home_wing.gd): three turned walnut legs on a stretcher ring, a broad walnut horizon ring at the sphere's
    middle with a paper band on its top, and a brass meridian ring through the poles, the axis tilted to a northern
    latitude. Marker_Globe at the sphere's centre. 1.05 m."""
    p = "CelestialGlobe"
    centre = 0.8
    radius = 0.23
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 6
        tube(kit, p, [(math.cos(a) * 0.3, 0.0, math.sin(a) * 0.3), (math.cos(a) * 0.24, 0.3, math.sin(a) * 0.24),
                      (math.cos(a) * 0.27, centre - 0.02, math.sin(a) * 0.27)], 0.022, WALNUT, sides=10,
             radii=[0.018, 0.026, 0.02])
        lathe(kit, p, [(0, 0), (0.03, 0), (0.032, 0.012), (0.022, 0.02), (0, 0.02)], WALNUT, sides=12,
              matrix=at(math.cos(a) * 0.3, 0.0, math.sin(a) * 0.3))
    torus(kit, p, (0, 0.24, 0), 0.25, 0.012, WALNUT, sides=8, segments=36)
    # The horizon ring: a flat walnut annulus, its top a paper band (the calendar and the signs, too fine to draw).
    lathe(kit, p, [(radius + 0.035, centre - 0.022), (radius + 0.075, centre - 0.022), (radius + 0.078, centre - 0.004),
                   (radius + 0.075, centre), (radius + 0.035, centre)], WALNUT, sides=48, crease=30.0)
    lathe(kit, p, [(radius + 0.04, centre + 0.0015), (radius + 0.07, centre + 0.0015)], PAPER, sides=48)
    # The meridian ring, in the plane of the axis, and the axis's pins at the poles.
    tilt = Matrix.Translation(v3(0, centre, 0)) @ Matrix.Rotation(math.radians(30.0), 4, "Z")
    pts = [tilt @ v3((radius + 0.018) * math.sin(2 * math.pi * k / 48), (radius + 0.018) * math.cos(2 * math.pi * k / 48), 0.0) for k in range(48)]
    tube(kit, p, pts, 0.007, BRASS, sides=6, closed=True)
    tube(kit, p, [tilt @ v3(0, -(radius + 0.03), 0), tilt @ v3(0, radius + 0.03, 0)], 0.004, BRASS, sides=6)
    # The meridian's foot: a brass shoe where it passes through the horizon ring, and a turned finial under it.
    lathe(kit, p, [(0, centre - radius - 0.06), (0.03, centre - radius - 0.06), (0.018, centre - radius - 0.02), (0, centre - radius - 0.02)],
          BRASS, sides=12)
    tube(kit, p, [(0, 0.24, 0), (0, centre - radius - 0.06, 0)], 0.016, WALNUT, sides=10)
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 6
        tube(kit, p, [(math.cos(a) * 0.25, 0.24, math.sin(a) * 0.25), (0.0, 0.24, 0.0)], 0.01, WALNUT, sides=8)
    kit.marker("Marker_Globe", (0.0, centre, 0.0))
    kit.collide((-0.32, 0.0, -0.32), (0.32, 1.05, 0.32))


def pen(kit: Kit, p, place: Matrix):
    """A fountain pen lying along +X: a black resin barrel and cap, a brass band at the cap's lip, a brass clip, a
    brass nib showing past the section. 0.142 m long."""
    turn = place @ Matrix.Rotation(-math.pi / 2, 4, "Z")   # the lathe's Y along +X, resting on its side
    lathe(kit, p, [(0, 0), (0.0045, 0.002), (0.0062, 0.012), (0.0066, 0.06), (0.0062, 0.072), (0.0046, 0.076), (0.0042, 0.088),
                   (0.0036, 0.095), (0, 0.095)], RESIN, sides=14, matrix=turn @ Matrix.Translation(v3(0, 0, 0)))
    lathe(kit, p, [(0, 0.09), (0.0038, 0.09), (0.0028, 0.108), (0.0012, 0.118), (0, 0.12)], BRASS, sides=10, matrix=turn)
    lathe(kit, p, [(0.0068, 0.058), (0.0068, 0.063)], BRASS, sides=14, matrix=turn)
    kit.box(p, (0.012, -0.001, 0.0066), (0.056, 0.001, 0.0096), BRASS, bevel=0.0006, segments=1, matrix=place)
    kit.box(p, (0.05, -0.0015, 0.0066), (0.056, 0.0015, 0.0085), BRASS, bevel=0.0006, segments=1, matrix=place)


def desk_set(kit: Kit):
    """What lies on the desk, seen from the chair: a stitched leather mat, a cloth notebook with its elastic, a fountain
    pen across it, a brass inkwell with its lid, a stoneware mug with a handle, a brass letter opener; the whole set at
    the desk's origin on its top (0.74 m), the sitter's side -Z. Replaces the desk's own leather pad."""
    p = "DeskSet"
    y = 0.0
    # The mat: a thick leather with a rolled edge, a stitch line inside it.
    kit.box(p, (-0.46, y, -0.37), (0.46, y + 0.005, 0.1), LEATHER, bevel=0.003, segments=2)
    for z in (-0.355, 0.085):
        kit.box(p, (-0.44, y + 0.005, z - 0.0007), (0.44, y + 0.0056, z + 0.0007), SOOT, bevel=0)
    for x in (-0.445, 0.445):
        kit.box(p, (x - 0.0007, y + 0.005, -0.355), (x + 0.0007, y + 0.0056, 0.085), SOOT, bevel=0)
    # The notebook: a dark cloth cover round a page block, an elastic band, an open leaf lifted a little.
    nb = Matrix.Translation(v3(0.12, y + 0.005, -0.12)) @ Matrix.Rotation(0.1, 4, "Y")
    kit.box(p, (-0.075, 0.0, -0.105), (0.075, 0.018, 0.105), "nordic_wool_dark", bevel=0.002, segments=2, matrix=nb)
    kit.box(p, (-0.07, 0.002, -0.1), (0.078, 0.016, 0.1), PAPER, bevel=0, matrix=nb)
    kit.box(p, (0.045, -0.0005, -0.106), (0.05, 0.0195, 0.106), SOOT, bevel=0, matrix=nb)
    pen(kit, p, Matrix.Translation(v3(-0.06, y + 0.0056 + 0.0066, -0.26)) @ Matrix.Rotation(0.35, 4, "Y"))
    # The inkwell: a square brass well with a hinged lid, on the mat's far corner.
    kit.box(p, (-0.39, y + 0.005, 0.01), (-0.33, y + 0.045, 0.07), BRASS, bevel=0.004, segments=2)
    lathe(kit, p, [(0, 0), (0.022, 0), (0.024, 0.01), (0.014, 0.018), (0.006, 0.02), (0, 0.02)], BRASS, sides=16, matrix=at(-0.36, y + 0.045, 0.04))
    # The mug: thrown stoneware with a thick wall, a handle, the rim a little uneven; coffee's shadow inside.
    mug = at(0.36, y, 0.0)
    lathe(kit, p, [(0, 0), (0.036, 0), (0.04, 0.005), (0.042, 0.06), (0.043, 0.092), (0.0395, 0.093), (0.038, 0.088), (0.037, 0.02), (0, 0.015)],
          STONEWARE, sides=20, matrix=mug)
    torus(kit, p, (0.36 + 0.055, y + 0.05, 0.0), 0.028, 0.007, STONEWARE, sides=7, segments=16, axis="z")
    # A brass letter opener and a paper clip's worth of brass beside the notebook.
    kit.box(p, (0.24, y + 0.0056, -0.3), (0.26, y + 0.0076, -0.16), BRASS, bevel=0.0008, segments=1, matrix=Matrix.Rotation(-0.08, 4, "Y"))
    kit.box(p, (0.236, y + 0.0056, -0.17), (0.264, y + 0.0096, -0.13), WALNUT, bevel=0.002, segments=1, matrix=Matrix.Rotation(-0.08, 4, "Y"))


MODELS = {
    "amphora": {"build": amphora, "group": "home"},
    "amphora_small": {"build": amphora_small, "group": "home"},
    "celestial_globe": {"build": celestial_globe, "group": "home"},
    "desk_set": {"build": desk_set, "group": "home"},
}
