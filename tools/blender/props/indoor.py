"""The indoor props: furniture and the things on it, for the lodge, Builder's hall (05), the mail room (07) and
Genesis's library. Nordic, minimal: oak, black timber, concrete, wool, linen, leather and brass.

Every prop's front faces -Z (where you sit, the open side of a shelf, a drawer's face), its origin at the centre of
its footprint on the floor. Static things only: nothing here stands for work in progress (the mail room's lit
pigeonholes come only from the mail desk's counts), so the instruments' screens are dark glass and the unfinished parts are simply parts lying on a bench.
"""
from __future__ import annotations

import math
import random

from mathutils import Matrix, Vector

from nordic_kit import Kit, v3
from outdoor import merge_into
from shapes import at, atlas_quad, book, book_stack as stack_books, books_row, cushion, lathe, leaf, pillow, torus, tube

OAK = "nordic_oak"
WALNUT = "nordic_walnut"
TIMBER = "nordic_timber_black"
STEEL = "nordic_steel_black"
WOOL = "nordic_wool"
WOOL_DARK = "nordic_wool_dark"
LINEN = "nordic_linen"
LEATHER = "nordic_leather"
BRASS = "nordic_brass"
CERAMIC = "nordic_ceramic"
STONEWARE = "nordic_stoneware"
CONCRETE = "nordic_concrete"
POWDER = "nordic_powder"
ALU = "nordic_aluminium"
IRON = "nordic_iron"
RUBBER = "nordic_rubber"
SHADE = "nordic_shade"
PAPER = "nordic_paper"
KRAFT = "nordic_kraft"


def leg(kit, p, x, z, h, w=0.04, material=OAK, taper=0.0):
    if taper:
        kit.prism(p, [(x - w / 2, z - w / 2), (x + w / 2, z - w / 2), (x + w / 2, z + w / 2), (x - w / 2, z + w / 2)],
                  "y", 0.0, h, material, bevel=0.002)
    else:
        kit.box(p, (x - w / 2, 0.0, z - w / 2), (x + w / 2, h, z + w / 2), material, bevel=0.004, segments=1, wall_run="v")


def rounded_rect(w, d, r, steps=3):
    pts = []
    for cx, cz, a0 in ((w / 2 - r, d / 2 - r, 0.0), (-w / 2 + r, d / 2 - r, 90.0), (-w / 2 + r, -d / 2 + r, 180.0),
                       (w / 2 - r, -d / 2 + r, 270.0)):
        for k in range(steps + 1):
            a = math.radians(a0 + 90.0 * k / steps)
            pts.append((cx + math.cos(a) * r, cz + math.sin(a) * r))
    return pts


# ---- the lodge -------------------------------------------------------------------------------------------------

def splayed_leg(kit, p, x, z, h, foot=0.016, top=0.025, splay=(0.0, 0.0), material=OAK, sides=12):
    """A turned leg standing at (x, z) under a top at height h, thicker at the top than at its foot, leaning out by
    splay (radians: its foot towards +x, +z)."""
    profile = [(0.0, 0.0), (foot, 0.0), (foot * 1.06, 0.012), (top, h - 0.004), (top * 0.92, h), (0.0, h)]
    place = (Matrix.Translation(v3(x, h, z)) @ Matrix.Rotation(splay[0], 4, "Z") @ Matrix.Rotation(-splay[1], 4, "X")
             @ Matrix.Translation(v3(0.0, -h, 0.0)))
    lathe(kit, p, profile, material, sides=sides, matrix=place)


def throw_pillow(kit, p, place, material, w=0.46, h=0.44):
    """A square throw pillow, thick in the middle and thin at its seam, standing on its edge in its frame (facing -Z)."""
    pillow(kit, p, (-w / 2, -h / 2, -0.035), (w / 2, h / 2, 0.035), material, 0.03, (0.012, 0.012, 0.06), matrix=place,
           cuts=5)


def sofa(kit: Kit, fabric=WOOL, w=2.4, d=0.95, pillows=(WOOL_DARK, LINEN), throw=WOOL_DARK):
    """A deep, low sofa: a thin oak frame on four turned oak legs, splayed a little; an upholstered base, back and
    rounded arms; three plump seat cushions and three back cushions leaning on the back, each with its seams and its
    swell; throw pillows and a throw folded over an arm. Faces -Z."""
    p = "Sofa"
    leg_h = 0.12
    for sx in (-1, 1):
        for sz in (-1, 1):
            splayed_leg(kit, p, sx * (w / 2 - 0.12), sz * (d / 2 - 0.11), leg_h, 0.017, 0.026, (sx * 0.1, sz * 0.1))
    # The frame: an oak rail round the base, its corners rounded.
    kit.prism(p, rounded_rect(w - 0.04, d - 0.04, 0.05), "y", leg_h, leg_h + 0.04, OAK, bevel=0.008, segments=2)
    y0 = leg_h + 0.04
    # The upholstered base, the back and the two arms.
    pillow(kit, p, (-w / 2 + 0.02, y0, -d / 2 + 0.02), (w / 2 - 0.02, y0 + 0.15, d / 2 - 0.02), fabric, 0.045,
           (0.0, 0.004, 0.012))
    pillow(kit, p, (-w / 2 + 0.03, y0 + 0.1, d / 2 - 0.2), (w / 2 - 0.03, 0.74, d / 2 - 0.01), fabric, 0.07,
           (0.0, 0.012, 0.016))
    arm = 0.17
    for x0 in (-w / 2 + 0.01, w / 2 - 0.01 - arm):
        pillow(kit, p, (x0, y0 + 0.08, -d / 2 + 0.02), (x0 + arm, 0.6, d / 2 - 0.03), fabric, 0.075, (0.018, 0.02, 0.006))
    # Three seat cushions between the arms, each plump, a seam between them.
    inner = w - 2 * (arm + 0.01) - 0.02
    sx0 = -w / 2 + arm + 0.02
    for k in range(3):
        x0 = sx0 + inner * k / 3 + 0.006
        x1 = x0 + inner / 3 - 0.012
        pillow(kit, p, (x0, y0 + 0.13, -d / 2 + 0.03), (x1, y0 + 0.31, d / 2 - 0.2), fabric, 0.06, (0.01, 0.028, 0.012))
        tilt = Matrix.Translation(v3((x0 + x1) / 2, y0 + 0.3, d / 2 - 0.36)) @ Matrix.Rotation(0.24, 4, "X")
        pillow(kit, p, (-(x1 - x0) / 2, 0.0, -0.1), ((x1 - x0) / 2, 0.44, 0.06), fabric, 0.07, (0.01, 0.012, 0.04),
               matrix=tilt)
    # Throw pillows leaning in the corners, a third by the other arm.
    for x, turn, mat in ((-w / 2 + 0.42, 0.42, pillows[0]), (-w / 2 + 0.7, -0.12, pillows[1]), (w / 2 - 0.46, -0.38, pillows[0])):
        place = (Matrix.Translation(v3(x, y0 + 0.5, d / 2 - 0.5)) @ Matrix.Rotation(turn, 4, "Y")
                 @ Matrix.Rotation(0.32, 4, "X"))
        throw_pillow(kit, p, place, mat)
    if throw:
        # A wool throw folded over the right arm: across its top and down its outer side, soft at the fold.
        x0 = w / 2 - 0.01 - arm
        pillow(kit, p, (x0 - 0.02, 0.6, -0.34), (x0 + arm + 0.02, 0.625, 0.1), throw, 0.012, (0.0, 0.006, 0.0), cuts=4)
        pillow(kit, p, (w / 2 - 0.005, 0.24, -0.34), (w / 2 + 0.018, 0.62, 0.1), throw, 0.01, (0.004, 0.0, 0.0), cuts=4)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, 0.45, d / 2))
    kit.collide((-w / 2, 0.45, d / 2 - 0.22), (w / 2, 0.74, d / 2))


def sofa_dark(kit: Kit):
    sofa(kit, WOOL_DARK, 2.3, 0.95, (LINEN, WOOL), LINEN)


def armchair(kit: Kit):
    """A wool armchair, a soft rounded tub on four turned oak legs splayed a little: an upholstered seat with a plump
    loose cushion, a back that curves into its arms, and a linen pillow. Faces -Z."""
    p = "Armchair"
    w, d = 0.82, 0.84
    leg_h = 0.17
    for sx in (-1, 1):
        for sz in (-1, 1):
            splayed_leg(kit, p, sx * (w / 2 - 0.09), sz * (d / 2 - 0.09), leg_h, 0.014, 0.022, (sx * 0.12, sz * 0.12))
    kit.prism(p, rounded_rect(w - 0.06, d - 0.06, 0.06), "y", leg_h, leg_h + 0.03, OAK, bevel=0.006, segments=2)
    y0 = leg_h + 0.03
    pillow(kit, p, (-w / 2 + 0.02, y0, -d / 2 + 0.02), (w / 2 - 0.02, y0 + 0.16, d / 2 - 0.02), WOOL, 0.05, (0.0, 0.0, 0.01))
    # The back and its arms: a tall back, and arms sweeping forward from it, rounded where they meet.
    back = Matrix.Translation(v3(0.0, y0 + 0.06, d / 2 - 0.15)) @ Matrix.Rotation(0.1, 4, "X")
    pillow(kit, p, (-w / 2 + 0.01, 0.0, -0.09), (w / 2 - 0.01, 0.6, 0.09), WOOL, 0.085, (0.0, 0.015, 0.02), matrix=back)
    for sx in (-1, 1):
        x0, x1 = (-w / 2 + 0.005, -w / 2 + 0.15) if sx < 0 else (w / 2 - 0.15, w / 2 - 0.005)
        pillow(kit, p, (x0, y0 + 0.08, -d / 2 + 0.03), (x1, 0.62, d / 2 - 0.06), WOOL, 0.07, (0.016, 0.016, 0.006))
    # The loose seat cushion between the arms, plump.
    pillow(kit, p, (-w / 2 + 0.155, y0 + 0.14, -d / 2 + 0.035), (w / 2 - 0.155, y0 + 0.3, d / 2 - 0.17), WOOL, 0.055,
           (0.008, 0.026, 0.01))
    place = Matrix.Translation(v3(0.04, y0 + 0.47, d / 2 - 0.36)) @ Matrix.Rotation(0.2, 4, "Y") @ Matrix.Rotation(0.28, 4, "X")
    throw_pillow(kit, p, place, LINEN, 0.42, 0.34)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, 0.62, d / 2))


def lounge_chair(kit: Kit):
    """A lounge chair: an oak frame with a slung leather seat and back on straps. Faces -Z."""
    p = "LoungeChair"
    for x in (-0.34, 0.34):
        kit.beam(p, (x, 0.02, -0.4), (x, 0.02, 0.36), 0.045, 0.04, OAK, bevel=0.005)
        kit.beam(p, (x, 0.02, -0.34), (x, 0.56, -0.3), 0.045, 0.045, OAK, bevel=0.005)
        kit.beam(p, (x, 0.02, 0.32), (x, 0.74, 0.44), 0.045, 0.045, OAK, bevel=0.005)
        kit.beam(p, (x, 0.58, -0.38), (x, 0.58, 0.38), 0.06, 0.035, OAK, bevel=0.005)
    kit.beam(p, (-0.34, 0.3, -0.32), (0.34, 0.3, -0.32), 0.04, 0.04, OAK, bevel=0.005)
    kit.beam(p, (-0.34, 0.22, 0.34), (0.34, 0.22, 0.34), 0.04, 0.04, OAK, bevel=0.005)
    seat = Matrix.Translation(v3(0, 0.33, -0.02)) @ Matrix.Rotation(-0.12, 4, "X")
    cushion(kit, p, (-0.31, -0.04, -0.3), (0.31, 0.04, 0.32), LEATHER, 0.03, matrix=seat)
    back = Matrix.Translation(v3(0, 0.3, 0.22)) @ Matrix.Rotation(0.42, 4, "X")
    cushion(kit, p, (-0.31, 0.0, -0.035), (0.31, 0.5, 0.035), LEATHER, 0.03, matrix=back)
    kit.collide((-0.37, 0.0, -0.4), (0.37, 0.58, 0.44))


def coffee_table(kit: Kit):
    """A low oak table, 1.3 x 0.7 m and 0.36 m high: a top with softly rounded corners and a rounded edge, four turned
    legs splayed a little, a shelf between them with rounded corners."""
    p = "CoffeeTable"
    kit.prism(p, rounded_rect(1.3, 0.7, 0.14, 6), "y", 0.325, 0.36, OAK, bevel=0.012, segments=3)
    for sx in (-1, 1):
        for sz in (-1, 1):
            splayed_leg(kit, p, sx * 0.52, sz * 0.24, 0.325, 0.016, 0.024, (sx * 0.07, sz * 0.07))
    kit.prism(p, rounded_rect(1.12, 0.5, 0.1, 5), "y", 0.1, 0.12, OAK, bevel=0.006, segments=2)
    kit.collide((-0.65, 0.0, -0.35), (0.65, 0.36, 0.35))


def rug(kit: Kit, w=3.0, d=2.2):
    """A thick wool rug with a darker woven border, 3 x 2.2 m."""
    p = "Rug"
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, 0.012, d / 2), WOOL, bevel=0.004, segments=1)
    m, band = 0.12, 0.07
    for lo, hi in (((-w / 2 + m, -d / 2 + m), (w / 2 - m, -d / 2 + m + band)), ((-w / 2 + m, d / 2 - m - band), (w / 2 - m, d / 2 - m)),
                   ((-w / 2 + m, -d / 2 + m + band), (-w / 2 + m + band, d / 2 - m - band)),
                   ((w / 2 - m - band, -d / 2 + m + band), (w / 2 - m, d / 2 - m - band))):
        kit.box(p, (lo[0], 0.0115, lo[1]), (hi[0], 0.0135, hi[1]), WOOL_DARK, bevel=0)
    for z in (-d / 2, d / 2):
        for k in range(40):
            x = -w / 2 + 0.06 + k * (w - 0.12) / 39
            kit.box(p, (x - 0.008, 0.0, z - 0.045 if z < 0 else z), (x + 0.008, 0.006, z if z < 0 else z + 0.045), LINEN, bevel=0)


def shelf_unit(kit, p, rng, w, d, h, levels, material=OAK, back=True, books=(), objects=()):
    """Open shelves: sides, a top, a plinth, `levels` boards (their heights), books on some, objects on others."""
    t = 0.025
    for x in (-w / 2, w / 2 - t):
        kit.box(p, (x, 0.0, -d / 2), (x + t, h, d / 2), material, bevel=0.003, segments=1, wall_run="v")
    kit.box(p, (-w / 2, h - t, -d / 2), (w / 2, h, d / 2), material, bevel=0.003, segments=1)
    kit.box(p, (-w / 2 + t, 0.0, -d / 2 + 0.03), (w / 2 - t, 0.08, d / 2), material, bevel=0)
    if back:
        kit.box(p, (-w / 2 + t, 0.08, d / 2 - 0.012), (w / 2 - t, h - t, d / 2), material, bevel=0, wall_run="v")
    for y in levels:
        kit.box(p, (-w / 2 + t, y - t, -d / 2), (w / 2 - t, y, d / 2 - 0.012), material, bevel=0.003, segments=1)
    tops = [0.08] + list(levels)
    ceilings = list(levels) + [h - t]
    count = 0
    for k, (y0, y1) in enumerate(zip(tops, ceilings)):
        if k in books:
            count += books_row(kit, "Books", rng, at(-w / 2 + t + 0.01, y0, -d / 2 + 0.03), w - 2 * t - 0.02, y1 - y0 - t,
                               d - 0.06, fill=0.82)
        elif k in objects:
            things(kit, p, rng, -w / 2 + t + 0.05, w / 2 - t - 0.05, y0, y1 - y0 - t, -d / 2 + 0.05)
    return count


def things(kit, p, rng, x0, x1, y, clearance, z):
    """A shelf's calm few objects: a vase, a bowl, a lidded box, a short stack of books, spaced out."""
    x = x0 + rng.uniform(0.0, 0.15)
    while x < x1 - 0.15:
        kind = rng.randrange(4)
        if kind == 0 and clearance > 0.25:
            r = rng.uniform(0.05, 0.08)
            hgt = min(clearance - 0.03, rng.uniform(0.16, 0.28))
            lathe(kit, p, [(0, 0), (r * 0.8, 0), (r, hgt * 0.4), (r * 0.55, hgt * 0.92), (r * 0.6, hgt), (r * 0.5, hgt),
                           (0, hgt * 0.95)], rng.choice([CERAMIC, STONEWARE]), sides=14, matrix=at(x + r, y, z + 0.1))
            x += 2 * r + rng.uniform(0.15, 0.35)
        elif kind == 1:
            r = rng.uniform(0.07, 0.11)
            lathe(kit, p, [(0, 0), (r * 0.5, 0), (r, r * 0.5), (r * 0.94, r * 0.52), (0, r * 0.08)], STONEWARE, sides=16,
                  matrix=at(x + r, y, z + 0.12))
            x += 2 * r + rng.uniform(0.15, 0.35)
        elif kind == 2:
            w = rng.uniform(0.12, 0.2)
            kit.box(p, (x, y, z + 0.04), (x + w, y + min(clearance - 0.03, 0.1), z + 0.2), WALNUT, bevel=0.004, segments=1)
            x += w + rng.uniform(0.15, 0.35)
        else:
            hgt = stack_books(kit, "Books", rng, at(x + 0.12, y, z + 0.12, rng.uniform(-0.2, 0.2)), rng.randint(2, 4))
            x += 0.3 + rng.uniform(0.1, 0.3)


def bookshelf(kit: Kit):
    """A tall open oak bookcase, 1.8 x 0.36 m, 2.2 m high: books on four shelves, a few things on two."""
    rng = random.Random(21)
    shelf_unit(kit, "Bookshelf", rng, 1.8, 0.36, 2.2, [0.44, 0.8, 1.16, 1.52, 1.88], books=(0, 1, 3, 4), objects=(2, 5))
    kit.collide((-0.9, 0.0, -0.18), (0.9, 2.2, 0.18))


def dining_table(kit: Kit, w=2.4, d=0.95):
    """A long oak dining table on four square legs, 0.74 m high."""
    p = "DiningTable"
    top = 0.74
    kit.box(p, (-w / 2, top - 0.04, -d / 2), (w / 2, top, d / 2), OAK, bevel=0.008, segments=2)
    for x in (-w / 2 + 0.12, w / 2 - 0.12):
        for z in (-d / 2 + 0.1, d / 2 - 0.1):
            leg(kit, p, x, z, top - 0.04, 0.06)
    for z in (-d / 2 + 0.1, d / 2 - 0.1):
        kit.box(p, (-w / 2 + 0.15, top - 0.13, z - 0.012), (w / 2 - 0.15, top - 0.04, z + 0.012), OAK, bevel=0)
    for x in (-w / 2 + 0.12, w / 2 - 0.12):
        kit.box(p, (x - 0.012, top - 0.13, -d / 2 + 0.13), (x + 0.012, top - 0.04, d / 2 - 0.13), OAK, bevel=0)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, top, d / 2))


def dining_chair(kit: Kit):
    """An oak chair with a woven linen seat and a curved spindle back. Faces -Z."""
    p = "DiningChair"
    seat = 0.45
    for x in (-0.2, 0.2):
        kit.beam(p, (x, 0.0, -0.2), (x, seat, -0.2), 0.034, 0.034, OAK, bevel=0.004)
        kit.beam(p, (x, 0.0, 0.2), (x + 0.0, 0.8, 0.24), 0.034, 0.034, OAK, bevel=0.004)
    for z in (-0.2, 0.2):
        kit.beam(p, (-0.2, seat - 0.02, z), (0.2, seat - 0.02, z), 0.03, 0.04, OAK, bevel=0.003)
    for x in (-0.2, 0.2):
        kit.beam(p, (x, seat - 0.02, -0.2), (x, seat - 0.02, 0.2), 0.03, 0.04, OAK, bevel=0.003)
        kit.beam(p, (x, 0.15, -0.2), (x, 0.15, 0.2), 0.02, 0.02, OAK, bevel=0)
    cushion(kit, p, (-0.21, seat, -0.22), (0.21, seat + 0.035, 0.22), LINEN, 0.012, segments=2)
    rail = [(-0.22 + 0.44 * k / 6, 0.78, 0.235 - 0.05 * math.sin(math.pi * k / 6)) for k in range(7)]
    tube(kit, p, rail, 0.02, OAK, sides=6)
    for k in range(1, 6):
        x = -0.22 + 0.44 * k / 6
        zr = 0.235 - 0.05 * math.sin(math.pi * k / 6)
        tube(kit, p, [(x, seat + 0.03, 0.205), (x, 0.77, zr)], 0.008, OAK, sides=5)
    kit.collide((-0.23, 0.0, -0.23), (0.23, 0.48, 0.25))


def kitchen_island(kit: Kit, w=2.4, d=0.95):
    """A kitchen block: black timber cabinets, a thick concrete top over a stool side (+Z), a sink and a black tap,
    a board and a bowl. Faces -Z (the cook's side)."""
    p = "KitchenIsland"
    top = 0.92
    body_d = d - 0.28
    kit.box(p, (-w / 2 + 0.04, 0.0, -d / 2 + 0.04), (w / 2 - 0.04, 0.08, -d / 2 + body_d), STEEL, bevel=0)
    kit.box(p, (-w / 2, 0.08, -d / 2), (w / 2, top - 0.05, -d / 2 + body_d), TIMBER, bevel=0.006, segments=1, wall_run="v")
    doors = 6
    for k in range(1, doors):
        x = -w / 2 + w * k / doors
        kit.box(p, (x - 0.003, 0.1, -d / 2 - 0.002), (x + 0.003, top - 0.07, -d / 2), "nordic_soot", bevel=0)
    for k in range(doors):
        x = -w / 2 + w * (k + 0.5) / doors
        kit.box(p, (x - 0.1, top - 0.11, -d / 2 - 0.02), (x + 0.1, top - 0.1, -d / 2), BRASS, bevel=0)
    sink = (-0.75, -0.25, -d / 2 + 0.1, -d / 2 + 0.5)
    y0, y1 = top - 0.05, top
    for lo, hi in (((-w / 2, -d / 2), (sink[0], d / 2)), ((sink[1], -d / 2), (w / 2, d / 2)),
                   ((sink[0], -d / 2), (sink[1], sink[2])), ((sink[0], sink[3]), (sink[1], d / 2))):
        kit.box(p, (lo[0], y0, lo[1]), (hi[0], y1, hi[1]), CONCRETE, bevel=0.004, segments=1)
    kit.box(p, (sink[0], y0 - 0.18, sink[2]), (sink[1], y0 - 0.17, sink[3]), "nordic_steel", bevel=0)
    for lo, hi in (((sink[0], sink[2]), (sink[0] + 0.01, sink[3])), ((sink[1] - 0.01, sink[2]), (sink[1], sink[3])),
                   ((sink[0], sink[2]), (sink[1], sink[2] + 0.01)), ((sink[0], sink[3] - 0.01), (sink[1], sink[3]))):
        kit.box(p, (lo[0], y0 - 0.18, lo[1]), (hi[0], y0, hi[1]), "nordic_steel", bevel=0)
    tap = [(-0.5, top, sink[3] + 0.06), (-0.5, top + 0.3, sink[3] + 0.06), (-0.5, top + 0.36, sink[3] - 0.02),
           (-0.5, top + 0.32, sink[3] - 0.18), (-0.5, top + 0.24, sink[3] - 0.2)]
    tube(kit, p, tap, 0.014, STEEL, sides=8)
    kit.box(p, (0.3, top, -0.25), (0.75, top + 0.025, 0.05), OAK, bevel=0.005, segments=1)
    lathe(kit, p, [(0, 0), (0.07, 0), (0.15, 0.08), (0.145, 0.085), (0, 0.012)], STONEWARE, sides=18, matrix=at(0.95, top, 0.25))
    for k, (x, z) in enumerate(((0.92, 0.22), (1.0, 0.3), (0.96, 0.28))):
        lathe(kit, p, [(0, 0), (0.035, 0.02), (0.038, 0.045), (0.02, 0.075), (0, 0.075)], "nordic_copper" if k == 1 else CERAMIC,
              sides=10, matrix=at(x, top + 0.02, z))
    lathe(kit, p, [(0, 0), (0.055, 0), (0.06, 0.16), (0.045, 0.2), (0.03, 0.2), (0, 0.19)], CERAMIC, sides=14, matrix=at(-1.0, top, 0.1))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, top, -d / 2 + body_d))
    kit.collide((-w / 2, top - 0.05, -d / 2), (w / 2, top, d / 2))


def kitchen_counter(kit: Kit, w=3.0, d=0.62):
    """A wall run: oak fronts under a concrete top, a hob, an open oak shelf over it with jars and plates. Its back
    (+Z) against the wall."""
    p = "KitchenCounter"
    top = 0.92
    kit.box(p, (-w / 2 + 0.04, 0.0, -d / 2 + 0.06), (w / 2 - 0.04, 0.1, d / 2), STEEL, bevel=0)
    kit.box(p, (-w / 2, 0.1, -d / 2), (w / 2, top - 0.04, d / 2), OAK, bevel=0.004, segments=1, wall_run="v")
    for k in range(1, 6):
        x = -w / 2 + w * k / 6
        kit.box(p, (x - 0.003, 0.12, -d / 2 - 0.002), (x + 0.003, top - 0.06, -d / 2), "nordic_soot", bevel=0)
    kit.box(p, (-w / 2, 0.5, -d / 2 - 0.002), (w / 2, 0.506, -d / 2), "nordic_soot", bevel=0)
    kit.box(p, (-w / 2 - 0.01, top - 0.04, -d / 2 - 0.02), (w / 2 + 0.01, top, d / 2), CONCRETE, bevel=0.004, segments=1)
    kit.box(p, (0.5, top, -0.22), (1.1, top + 0.006, 0.22), "nordic_screen", bevel=0)
    for x, z, r in ((0.65, -0.08, 0.09), (0.95, -0.08, 0.07), (0.65, 0.12, 0.07), (0.95, 0.12, 0.09)):
        torus(kit, p, (x, top + 0.007, z), r, 0.002, "nordic_steel", sides=3, segments=16)
    # The shelf and what is on it.
    sy = 1.52
    kit.box(p, (-w / 2, sy - 0.035, d / 2 - 0.3), (w / 2, sy, d / 2), OAK, bevel=0.004, segments=1)
    for x in (-w / 2 + 0.3, w / 2 - 0.3):
        kit.box(p, (x - 0.01, sy - 0.18, d / 2 - 0.02), (x + 0.01, sy - 0.035, d / 2), STEEL, bevel=0)
        kit.box(p, (x - 0.01, sy - 0.05, d / 2 - 0.26), (x + 0.01, sy - 0.035, d / 2), STEEL, bevel=0)
    rng = random.Random(8)
    x = -w / 2 + 0.15
    while x < w / 2 - 0.2:
        kind = rng.randrange(3)
        if kind == 0:
            r = rng.uniform(0.045, 0.06)
            lathe(kit, p, [(0, 0), (r, 0), (r, 0.16), (r * 0.8, 0.17), (r * 0.8, 0.19), (0, 0.19)],
                  rng.choice([CERAMIC, STONEWARE, "nordic_glass"]), sides=12, matrix=at(x + r, sy, d / 2 - 0.15))
            x += 2 * r + 0.06
        elif kind == 1:
            for k in range(rng.randint(3, 6)):
                lathe(kit, p, [(0, 0), (0.09, 0), (0.12, 0.018), (0.115, 0.02), (0, 0.006)], CERAMIC, sides=16,
                      matrix=at(x + 0.12, sy + k * 0.016, d / 2 - 0.15))
            x += 0.3
        else:
            x += rng.uniform(0.15, 0.4)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, top, d / 2))


def bar_stool(kit: Kit):
    """A counter stool: a round oak seat on four black steel legs with a foot ring, 0.66 m."""
    p = "BarStool"
    lathe(kit, p, [(0, 0.62), (0.17, 0.62), (0.18, 0.64), (0.17, 0.66), (0, 0.66)], OAK, sides=20)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        tube(kit, p, [(math.cos(a) * 0.19, 0.0, math.sin(a) * 0.19), (math.cos(a) * 0.12, 0.62, math.sin(a) * 0.12)], 0.012, STEEL, sides=6)
    torus(kit, p, (0, 0.24, 0), 0.165, 0.008, STEEL, sides=5, segments=20)
    kit.collide((-0.2, 0.0, -0.2), (0.2, 0.66, 0.2))


def pot(kit, p, r, h, material=STONEWARE, soil=True):
    lathe(kit, p, [(0, 0), (r * 0.78, 0), (r, h * 0.85), (r * 1.02, h), (r * 0.94, h), (r * 0.92, h * 0.9), (0, h * 0.9)],
          material, sides=18)
    if soil:
        kit.disc(p, (0, h * 0.9 + 0.001, 0), (0, 1, 0), r * 0.92, "nordic_soil", sides=18)


def foliage(kit, p, rng, points, count, size, spread, droop=0.3):
    """Leaves scattered round `points` (tips of twigs), each turned outwards and a little down."""
    for k in range(count):
        base = Vector(points[k % len(points)]) + Vector((rng.uniform(-spread, spread), rng.uniform(-spread * 0.6, spread * 0.6),
                                                         rng.uniform(-spread, spread)))
        out = Vector((rng.uniform(-1, 1), rng.uniform(-droop, 0.6), rng.uniform(-1, 1))).normalized()
        up = Vector((rng.uniform(-0.3, 0.3), 1.0, rng.uniform(-0.3, 0.3)))
        length = size * rng.uniform(0.75, 1.2)
        leaf(kit, p, base, out, up, length, length * rng.uniform(0.32, 0.42))


def plant_tree(kit: Kit):
    """An olive tree in a big dark pot, 1.75 m: a twisting trunk, a few limbs, small leaves."""
    p = "PlantTree"
    rng = random.Random(31)
    pot(kit, p, 0.27, 0.48)
    trunk = [(0.0, 0.43, 0.0), (0.03, 0.75, 0.02), (-0.02, 1.05, 0.05), (0.02, 1.25, 0.0)]
    tube(kit, p, trunk, 0.04, "nordic_bark", sides=7, radii=[0.05, 0.04, 0.032, 0.025])
    tips = []
    for k in range(6):
        a = k * 1.1 + rng.uniform(0, 0.5)
        start = Vector(trunk[1 + k % 3])
        reach = rng.uniform(0.25, 0.45)
        end = start + Vector((math.cos(a) * reach, rng.uniform(0.2, 0.45), math.sin(a) * reach))
        tube(kit, p, [start, start.lerp(end, 0.5) + Vector((0, 0.04, 0)), end], 0.015, "nordic_bark", sides=5, radii=[0.018, 0.012, 0.006])
        tips += [end, start.lerp(end, 0.6)]
    tips.append(Vector(trunk[-1]) + Vector((0, 0.15, 0)))
    foliage(kit, p, rng, tips, 420, 0.085, 0.16)
    kit.collide((-0.27, 0.0, -0.27), (0.27, 0.48, 0.27))


def plant_floor(kit: Kit):
    """A fiddle-leaf fig in a pale pot, 1.2 m: big leaves up two stems."""
    p = "PlantFloor"
    rng = random.Random(41)
    pot(kit, p, 0.2, 0.36, CERAMIC)
    for k, (dx, dz, h) in enumerate(((0.03, 0.0, 1.15), (-0.05, 0.04, 0.9))):
        stem = [(dx, 0.33, dz), (dx * 1.5, h * 0.6, dz * 1.4), (dx * 2, h, dz * 2)]
        tube(kit, p, stem, 0.012, "nordic_bark", sides=5, radii=[0.014, 0.011, 0.007])
        for j in range(9):
            y = 0.5 + (h - 0.5) * j / 8
            a = j * 2.4 + k
            base = Vector((dx * 1.5, y, dz * 1.5))
            out = Vector((math.cos(a), rng.uniform(0.1, 0.5), math.sin(a)))
            leaf(kit, p, base, out, Vector((0, 1, 0)), rng.uniform(0.2, 0.28), 0.17, fold=0.12)
    kit.collide((-0.2, 0.0, -0.2), (0.2, 0.36, 0.2))


def plant_pot(kit: Kit):
    """A small trailing plant in a white pot, for a shelf or a table: leaves spilling over the rim."""
    p = "PlantPot"
    rng = random.Random(51)
    pot(kit, p, 0.09, 0.15, CERAMIC)
    for k in range(7):
        a = k * 0.9
        pts = [(math.cos(a) * 0.03, 0.15, math.sin(a) * 0.03), (math.cos(a) * 0.1, 0.19, math.sin(a) * 0.1),
               (math.cos(a) * 0.14, 0.12 - k * 0.012, math.sin(a) * 0.14), (math.cos(a) * 0.15, 0.02 - k * 0.02, math.sin(a) * 0.15)]
        tube(kit, p, pts, 0.003, "nordic_leaf", sides=3, caps=False)
        foliage(kit, p, rng, pts[1:], 5, 0.05, 0.02, droop=0.8)


def floor_lamp(kit: Kit):
    """A brass floor lamp with a linen drum shade, 1.6 m; the bulb at Marker_Light."""
    p = "FloorLamp"
    lathe(kit, p, [(0, 0), (0.15, 0), (0.15, 0.015), (0.13, 0.025), (0.012, 0.03), (0, 0.03)], IRON, sides=20)
    tube(kit, p, [(0, 0.03, 0), (0, 1.38, 0)], 0.011, BRASS, sides=8)
    lathe(kit, p, [(0.2, 1.3), (0.2, 1.62)], SHADE, sides=24, smooth=True)
    lathe(kit, p, [(0.195, 1.62), (0.195, 1.3)], SHADE, sides=24, smooth=True)
    for y in (1.3, 1.62):
        torus(kit, p, (0, y, 0), 0.2, 0.003, BRASS, sides=4, segments=24)
    tube(kit, p, [(0, 1.38, 0), (0, 1.47, 0)], 0.02, BRASS, sides=8)
    lathe(kit, p, [(0, 1.47), (0.03, 1.48), (0.03, 1.52), (0, 1.55)], "nordic_flame", sides=10)
    kit.marker("Marker_Light", (0.0, 1.5, 0.0))
    kit.collide((-0.15, 0.0, -0.15), (0.15, 1.62, 0.15))


def table_lamp(kit: Kit):
    """A table lamp: a round glazed stoneware base, a brass neck, a linen shade; 0.55 m."""
    p = "TableLamp"
    lathe(kit, p, [(0, 0), (0.06, 0), (0.1, 0.07), (0.09, 0.17), (0.03, 0.22), (0.015, 0.24), (0, 0.24)], STONEWARE, sides=18)
    tube(kit, p, [(0, 0.24, 0), (0, 0.38, 0)], 0.008, BRASS, sides=6)
    lathe(kit, p, [(0.17, 0.32), (0.12, 0.55)], SHADE, sides=20)
    lathe(kit, p, [(0.118, 0.55), (0.168, 0.32)], SHADE, sides=20)
    kit.marker("Marker_Light", (0.0, 0.42, 0.0))


def vase_branches(kit: Kit):
    """A tall ceramic vase of bare branches."""
    p = "VaseBranches"
    rng = random.Random(61)
    lathe(kit, p, [(0, 0), (0.07, 0), (0.1, 0.12), (0.08, 0.3), (0.045, 0.36), (0.05, 0.4), (0.04, 0.4), (0, 0.37)], CERAMIC, sides=16)
    for k in range(6):
        a = rng.uniform(0, 2 * math.pi)
        tilt = rng.uniform(0.1, 0.35)
        hgt = rng.uniform(0.55, 0.9)
        start = Vector((math.cos(a) * 0.02, 0.32, math.sin(a) * 0.02))
        end = start + Vector((math.cos(a) * hgt * tilt, hgt, math.sin(a) * hgt * tilt))
        tube(kit, p, [start, start.lerp(end, 0.5) + Vector((rng.uniform(-0.03, 0.03), 0, rng.uniform(-0.03, 0.03))), end],
             0.005, "nordic_bark", sides=4, radii=[0.006, 0.004, 0.002])
        for j in range(3):
            twig = start.lerp(end, rng.uniform(0.4, 0.85))
            tube(kit, p, [twig, twig + Vector((rng.uniform(-0.12, 0.12), rng.uniform(0.05, 0.15), rng.uniform(-0.12, 0.12)))],
                 0.002, "nordic_bark", sides=3, caps=False)


def bowl(kit: Kit):
    """A wide stoneware bowl."""
    lathe(kit, "Bowl", [(0, 0), (0.06, 0), (0.15, 0.07), (0.16, 0.085), (0.15, 0.085), (0.0, 0.015)], STONEWARE, sides=24)


def book_stack(kit: Kit):
    """Three books lying in a stack."""
    stack_books(kit, "Books", random.Random(71), at(0, 0, 0), 3)


# ---- Builder's hall (05) --------------------------------------------------------------------------------------

def bins(kit, p, rng, x0, x1, y, z, depth, height, label=True):
    """A row of open-fronted parts bins (side profile cut low at the front), each with a paper label."""
    w = rng.choice([0.1, 0.13, 0.16])
    x = x0
    while x + w <= x1 + 1e-4:
        outline = [(z, y), (z + depth, y), (z + depth, y + height), (z + depth * 0.35, y + height), (z, y + height * 0.55)]
        kit.prism(p, [(q, yy) for q, yy in outline], "x", x + 0.004, x + w - 0.004, POWDER)
        if label:
            kit.box(p, (x + w * 0.2, y + height * 0.2, z - 0.001), (x + w * 0.8, y + height * 0.4, z), PAPER, bevel=0)
        x += w


def parts_shelf(kit: Kit):
    """Steel shelving stocked for a workshop (05): parts bins on three levels, boxes, spools of wire and coils on the
    others. 1.2 x 0.45 m, 2.0 m high; open to -Z."""
    p = "PartsShelf"
    rng = random.Random(81)
    w, d, h = 1.2, 0.45, 2.0
    for x in (-w / 2, w / 2 - 0.03):
        for z in (-d / 2, d / 2 - 0.03):
            kit.box(p, (x, 0.0, z), (x + 0.03, h, z + 0.03), STEEL, bevel=0, wall_run="v")
    levels = [0.08, 0.46, 0.84, 1.22, 1.6, 1.98]
    for y in levels:
        kit.box(p, (-w / 2, y - 0.025, -d / 2), (w / 2, y, d / 2), POWDER, bevel=0.003, segments=1)
    for k, y in enumerate(levels[:-1]):
        if k in (1, 2, 3):
            for row in range(2):
                bins(kit, p, rng, -w / 2 + 0.035, w / 2 - 0.035, y + row * 0.15, -d / 2 + 0.02, d - 0.05, 0.13, label=True)
        else:
            x = -w / 2 + 0.06
            while x < w / 2 - 0.2:
                kind = rng.randrange(3)
                if kind == 0:
                    bw, bh = rng.uniform(0.18, 0.32), rng.uniform(0.12, 0.28)
                    kit.box(p, (x, y, -d / 2 + 0.05), (x + bw, y + bh, d / 2 - 0.05), KRAFT, bevel=0.003, segments=1)
                    kit.box(p, (x + bw * 0.3, y + bh * 0.5, -d / 2 + 0.049), (x + bw * 0.7, y + bh * 0.7, -d / 2 + 0.05), PAPER, bevel=0)
                    x += bw + 0.04
                elif kind == 1:
                    r = rng.uniform(0.06, 0.08)
                    for j in range(rng.randint(1, 3)):
                        lathe(kit, p, [(0, 0), (r, 0), (r, 0.012), (r * 0.6, 0.014), (r * 0.6, 0.066), (r, 0.068), (r, 0.08),
                                       (0, 0.08)], rng.choice(["nordic_copper", RUBBER, "nordic_rope"]), sides=12,
                              matrix=at(x + r, y + j * 0.08, -d / 2 + 0.14))
                    x += 2 * r + 0.06
                else:
                    torus(kit, p, (x + 0.11, y + 0.015, -d / 2 + 0.2), 0.09, 0.012, RUBBER, sides=5, segments=16)
                    x += 0.26
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def parts_bins(kit: Kit):
    """A row of open-fronted parts bins two tiers high, 1.0 m long, 0.3 m deep: for an open shelf (05). Faces -Z."""
    rng = random.Random(83)
    for row in range(2):
        bins(kit, "PartsBins", rng, -0.5, 0.5, row * 0.13, -0.15, 0.28, 0.12)


def spools(kit: Kit):
    """Three spools of wire and cord and a coil of cable, for a shelf."""
    p = "Spools"
    for k, (x, mat) in enumerate(((-0.2, "nordic_copper"), (-0.05, RUBBER), (0.1, "nordic_rope"))):
        r = 0.065
        lathe(kit, p, [(0, 0), (r, 0), (r, 0.012), (r * 0.6, 0.014), (r * 0.6, 0.066), (r, 0.068), (r, 0.08), (0, 0.08)],
              mat, sides=12, matrix=at(x, 0.0, 0.0))
    torus(kit, p, (0.28, 0.015, 0.0), 0.085, 0.012, RUBBER, sides=5, segments=16)


def wrench(kit, p, x, y, length, z=0.0):
    t = 0.006
    head = length * 0.16
    outline = [(x - 0.008, y), (x + 0.008, y), (x + 0.01, y - length + head), (x + head * 0.6, y - length + head * 0.7),
               (x + head * 0.45, y - length), (x + 0.008, y - length + head * 0.35), (x - 0.008, y - length + head * 0.35),
               (x - head * 0.45, y - length), (x - head * 0.6, y - length + head * 0.7), (x - 0.01, y - length + head)]
    kit.prism(p, outline, "z", z - t, z, "nordic_steel")


def pegboard(kit: Kit):
    """A birch pegboard in an oak frame with the hand tools on it (05): wrenches by size, screwdrivers, pliers, a
    hammer, a saw, calipers. 1.2 x 0.9 m; its face to -Z, its back (the origin's plane) against the wall."""
    p = "Pegboard"
    w, h = 1.2, 0.9
    z = -0.02
    atlas_quad(kit, p, [(w / 2, 0.0, z), (-w / 2, 0.0, z), (-w / 2, h, z), (w / 2, h, z)], "pegboard", (0, 0, -1), repeat=(3, 2))
    for lo, hi in (((-w / 2 - 0.03, -0.03), (w / 2 + 0.03, 0.0)), ((-w / 2 - 0.03, h), (w / 2 + 0.03, h + 0.03)),
                   ((-w / 2 - 0.03, 0.0), (-w / 2, h)), ((w / 2, 0.0), (w / 2 + 0.03, h))):
        kit.box(p, (lo[0], lo[1], z - 0.008), (hi[0], hi[1], 0.0), OAK, bevel=0.003, segments=1)
    zt = z - 0.012
    for k in range(7):
        wrench(kit, p, -0.52 + k * 0.055, 0.82, 0.14 + k * 0.025, zt)
        tube(kit, p, [(-0.52 + k * 0.055, 0.83, z), (-0.52 + k * 0.055, 0.83, zt - 0.02)], 0.003, "nordic_steel", sides=4)
    for k in range(6):
        x = 0.02 + k * 0.05
        r = 0.012 + (k % 2) * 0.003
        tube(kit, p, [(x, 0.84, zt - 0.015), (x, 0.74, zt - 0.015)], r, rng_material(k), sides=6)
        tube(kit, p, [(x, 0.74, zt - 0.015), (x, 0.58 - k * 0.012, zt - 0.015)], 0.003, "nordic_steel", sides=4)
        kit.box(p, (x - 0.02, 0.84, zt - 0.03), (x + 0.02, 0.85, z), STEEL, bevel=0)
    for k in range(2):
        x = 0.4 + k * 0.1
        for s in (-1, 1):
            tube(kit, p, [(x, 0.83, zt - 0.01), (x + s * 0.008, 0.72, zt - 0.01), (x + s * 0.03, 0.6, zt - 0.01)], 0.007,
                 "nordic_leather" if k == 0 else RUBBER, sides=5)
        kit.box(p, (x - 0.012, 0.72, zt - 0.02), (x + 0.012, 0.86, zt - 0.005), "nordic_steel", bevel=0)
    # A hammer and a saw on the lower half, calipers and a square.
    kit.beam(p, (-0.45, 0.15, zt - 0.02), (-0.45, 0.45, zt - 0.02), 0.024, 0.03, OAK, bevel=0.004)
    kit.box(p, (-0.5, 0.45, zt - 0.04), (-0.38, 0.48, zt), IRON, bevel=0.004, segments=1)
    kit.box(p, (-0.3, 0.12, zt - 0.003), (0.15, 0.22, zt), "nordic_steel", bevel=0)
    kit.box(p, (0.15, 0.1, zt - 0.025), (0.27, 0.26, zt), OAK, bevel=0.01, segments=2)
    kit.box(p, (0.35, 0.1, zt - 0.004), (0.37, 0.45, zt), "nordic_steel", bevel=0)
    kit.box(p, (0.35, 0.43, zt - 0.004), (0.52, 0.45, zt), "nordic_steel", bevel=0)
    kit.box(p, (-0.25, 0.3, zt - 0.006), (0.0, 0.32, zt), "nordic_steel", bevel=0)
    kit.box(p, (-0.24, 0.32, zt - 0.006), (-0.225, 0.4, zt), "nordic_steel", bevel=0)
    kit.box(p, (-0.2, 0.32, zt - 0.006), (-0.185, 0.38, zt), "nordic_steel", bevel=0)


def rng_material(k):
    return [OAK, "nordic_leather", RUBBER, OAK, "nordic_copper", RUBBER][k % 6]


def tool_chest(kit: Kit):
    """A rolling tool chest: grey powder-coat drawers with long pulls, a rubber mat on top, casters. Faces -Z."""
    p = "ToolChest"
    w, d, h = 0.72, 0.46, 0.95
    for x in (-w / 2 + 0.06, w / 2 - 0.06):
        for z in (-d / 2 + 0.06, d / 2 - 0.06):
            kit.box(p, (x - 0.02, 0.06, z - 0.02), (x + 0.02, 0.09, z + 0.02), STEEL, bevel=0)
            torus(kit, p, (x, 0.04, z), 0.025, 0.012, RUBBER, sides=4, segments=10, axis="x")
    kit.box(p, (-w / 2, 0.09, -d / 2), (w / 2, h - 0.01, d / 2), POWDER, bevel=0.008, segments=1)
    kit.box(p, (-w / 2 + 0.01, h - 0.01, -d / 2 + 0.01), (w / 2 - 0.01, h, d / 2 - 0.01), RUBBER, bevel=0)
    y = 0.12
    for k, dh in enumerate((0.22, 0.16, 0.12, 0.1, 0.08, 0.08)):
        kit.box(p, (-w / 2 + 0.02, y, -d / 2 - 0.004), (w / 2 - 0.02, y + dh - 0.008, -d / 2), POWDER, bevel=0.002, segments=1)
        kit.box(p, (-w / 2 + 0.06, y + dh - 0.04, -d / 2 - 0.02), (w / 2 - 0.06, y + dh - 0.028, -d / 2 - 0.004), "nordic_steel", bevel=0)
        y += dh
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def cable_tray(kit: Kit, length=3.0, drop=0.6):
    """A ladder cable tray along X, 0.3 m wide, with cables in it, hung from the ceiling on rods `drop` long (their
    tops at y = drop: put the origin `drop` under the ceiling)."""
    p = "CableTray"
    w = 0.3
    for z in (-w / 2, w / 2):
        kit.box(p, (-length / 2, 0.0, z - 0.005), (length / 2, 0.06, z + 0.005), "nordic_steel", bevel=0)
    k = 0
    x = -length / 2 + 0.1
    while x < length / 2:
        kit.box(p, (x - 0.015, 0.0, -w / 2), (x + 0.015, 0.012, w / 2), "nordic_steel", bevel=0)
        x += 0.25
    for j, (z, r, mat) in enumerate(((-0.08, 0.012, RUBBER), (-0.04, 0.009, RUBBER), (0.0, 0.015, RUBBER), (0.05, 0.008, "nordic_copper"),
                                     (0.09, 0.011, RUBBER))):
        pts = [(-length / 2 - 0.02, 0.012 + r, z + 0.01 * math.sin(i + j)) for i in range(1)]
        pts += [(-length / 2 + length * i / 6, 0.012 + r + (0.004 if i % 2 else 0), z + 0.006 * math.sin(i * 1.7 + j)) for i in range(1, 6)]
        pts += [(length / 2 + 0.02, 0.012 + r, z)]
        tube(kit, p, pts, r, mat, sides=5)
    for x in (-length / 2 + 0.2, length / 2 - 0.2):
        for z in (-w / 2 - 0.02, w / 2 + 0.02):
            tube(kit, p, [(x, -0.02, z), (x, drop, z)], 0.005, "nordic_steel", sides=4)
        kit.box(p, (x - 0.02, -0.03, -w / 2 - 0.04), (x + 0.02, -0.0, w / 2 + 0.04), STEEL, bevel=0)


def knob(kit, p, x, y, z, r=0.012, material=STEEL):
    lathe(kit, p, [(0, 0), (r, 0), (r * 0.9, 0.018), (0, 0.02)], material, sides=10,
          matrix=Matrix.Translation(v3(x, y, z)) @ Matrix.Rotation(-math.pi / 2, 4, "X"))


def bench_instrument(kit: Kit):
    """A bench instrument (an oscilloscope's kind): grey housing, a dark glass screen (off: it shows nothing), knobs
    and a carrying handle. 0.36 x 0.3 m, 0.2 m high; faces -Z."""
    p = "Instrument"
    w, d, h = 0.36, 0.3, 0.2
    for x in (-w / 2 + 0.03, w / 2 - 0.03):
        for z in (-d / 2 + 0.03, d / 2 - 0.03):
            kit.box(p, (x - 0.015, 0.0, z - 0.015), (x + 0.015, 0.012, z + 0.015), RUBBER, bevel=0)
    kit.box(p, (-w / 2, 0.012, -d / 2), (w / 2, h, d / 2), POWDER, bevel=0.01, segments=2)
    kit.box(p, (-w / 2 + 0.02, 0.04, -d / 2 - 0.004), (0.04, h - 0.03, -d / 2 + 0.001), "nordic_screen", bevel=0)
    for k in range(6):
        knob(kit, p, 0.08 + (k % 2) * 0.06, 0.06 + (k // 2) * 0.045, -d / 2 - 0.02, 0.011 if k % 2 else 0.015)
    tube(kit, p, [(-w / 2 - 0.01, 0.08, -d / 2 + 0.04), (-w / 2 - 0.03, h + 0.02, -d / 2 + 0.04), (-w / 2 - 0.03, h + 0.02, d / 2 - 0.04),
                  (-w / 2 - 0.01, 0.08, d / 2 - 0.04)], 0.008, STEEL, sides=5)


def microscope(kit: Kit):
    """A stereo microscope on a black base: an arm, a stage, two eyepieces. About 0.45 m."""
    p = "Microscope"
    kit.box(p, (-0.12, 0.0, -0.15), (0.12, 0.04, 0.12), STEEL, bevel=0.008, segments=1)
    tube(kit, p, [(0, 0.04, 0.09), (0, 0.38, 0.09)], 0.018, "nordic_steel", sides=10)
    kit.box(p, (-0.04, 0.24, 0.0), (0.04, 0.3, 0.11), POWDER, bevel=0.008, segments=1)
    lathe(kit, p, [(0, 0.12), (0.04, 0.12), (0.045, 0.22), (0.035, 0.26), (0, 0.26)], POWDER, sides=14, matrix=at(0, 0.06, 0.0))
    for x in (-0.025, 0.025):
        tube(kit, p, [(x, 0.32, 0.0), (x * 1.6, 0.42, -0.07)], 0.014, STEEL, sides=8)
        lathe(kit, p, [(0, 0), (0.018, 0), (0.018, 0.03), (0, 0.03)], RUBBER, sides=10,
              matrix=Matrix.Translation(v3(x * 1.6, 0.42, -0.07)) @ Matrix.Rotation(-0.6, 4, "X"))
    kit.box(p, (-0.07, 0.04, -0.07), (0.07, 0.05, 0.05), "nordic_glass", bevel=0)


def printer_3d(kit: Kit):
    """A small enclosed 3D printer: an aluminium frame, glass sides, a bed, a gantry, a spool on its side, its
    screen dark. On its bed, a printed part left from a finished print. 0.46 m."""
    p = "Printer"
    s = 0.46
    for x in (-s / 2, s / 2 - 0.02):
        for z in (-s / 2, s / 2 - 0.02):
            kit.box(p, (x, 0.0, z), (x + 0.02, s, z + 0.02), ALU, bevel=0, wall_run="v")
    for y in (0.0, 0.08, s - 0.02):
        for lo, hi in (((-s / 2, -s / 2), (s / 2, -s / 2 + 0.02)), ((-s / 2, s / 2 - 0.02), (s / 2, s / 2)),
                       ((-s / 2, -s / 2), (-s / 2 + 0.02, s / 2)), ((s / 2 - 0.02, -s / 2), (s / 2, s / 2))):
            kit.box(p, (lo[0], y, lo[1]), (hi[0], y + 0.02, hi[1]), ALU, bevel=0)
    kit.box(p, (-s / 2, 0.0, -s / 2), (s / 2, 0.08, s / 2), STEEL, bevel=0.004, segments=1)
    kit.box(p, (-0.08, 0.02, -s / 2 - 0.004), (0.08, 0.06, -s / 2), "nordic_screen", bevel=0)
    for corners, n in (([(s / 2, 0.08, -s / 2), (-s / 2, 0.08, -s / 2), (-s / 2, s, -s / 2), (s / 2, s, -s / 2)], (0, 0, -1)),
                       ([(-s / 2, 0.08, -s / 2), (-s / 2, 0.08, s / 2), (-s / 2, s, s / 2), (-s / 2, s, -s / 2)], (-1, 0, 0)),
                       ([(s / 2, 0.08, s / 2), (s / 2, 0.08, -s / 2), (s / 2, s, -s / 2), (s / 2, s, s / 2)], (1, 0, 0))):
        kit.quad(p, corners, "nordic_glass", uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
    kit.box(p, (-0.17, 0.12, -0.17), (0.17, 0.13, 0.17), "nordic_board", bevel=0)
    kit.box(p, (-0.2, 0.34, -0.015), (0.2, 0.36, 0.015), ALU, bevel=0)
    kit.box(p, (0.02, 0.3, -0.04), (0.09, 0.38, 0.04), STEEL, bevel=0.004, segments=1)
    # The part: a stepped block with a hole, in pale filament.
    kit.box(p, (-0.07, 0.13, -0.05), (0.05, 0.16, 0.06), CERAMIC, bevel=0.002, segments=1)
    kit.box(p, (-0.07, 0.16, -0.05), (-0.01, 0.2, 0.06), CERAMIC, bevel=0.002, segments=1)
    lathe(kit, p, [(0.0, 0.0), (0.1, 0.0), (0.1, 0.012), (0.04, 0.012), (0.04, 0.06), (0.1, 0.06), (0.1, 0.072), (0.0, 0.072)],
          "nordic_copper", sides=16, matrix=Matrix.Translation(v3(s / 2 + 0.005, 0.3, 0.0)) @ Matrix.Rotation(-math.pi / 2, 4, "Z"))


def vise(kit: Kit):
    """A cast-iron bench vise with its handle. Its jaws along X; it bolts to a bench's edge."""
    p = "Vise"
    kit.box(p, (-0.07, 0.0, -0.08), (0.07, 0.03, 0.12), IRON, bevel=0.006, segments=1)
    kit.box(p, (-0.05, 0.03, 0.0), (0.05, 0.12, 0.1), IRON, bevel=0.01, segments=2)
    kit.box(p, (-0.05, 0.03, -0.12), (0.05, 0.12, -0.05), IRON, bevel=0.01, segments=2)
    kit.box(p, (-0.025, 0.04, -0.06), (0.025, 0.08, 0.02), "nordic_steel", bevel=0.003, segments=1)
    for z in (-0.05, 0.0):
        kit.box(p, (-0.06, 0.1, z - 0.004 if z < 0 else z), (0.06, 0.13, z if z < 0 else z + 0.004), "nordic_steel", bevel=0)
    tube(kit, p, [(0, 0.06, -0.12), (0, 0.06, -0.19)], 0.01, "nordic_steel", sides=8)
    tube(kit, p, [(-0.1, 0.06, -0.19), (0.1, 0.06, -0.19)], 0.006, "nordic_steel", sides=6)


def soldering_station(kit: Kit):
    """A soldering station: a dark box with its dial, an iron in a coiled stand, a brass tip cleaner."""
    p = "Soldering"
    kit.box(p, (-0.08, 0.0, -0.06), (0.08, 0.09, 0.08), POWDER, bevel=0.006, segments=1)
    kit.box(p, (-0.06, 0.03, -0.061), (-0.01, 0.06, -0.06), "nordic_screen", bevel=0)
    knob(kit, p, 0.04, 0.045, -0.062, 0.016)
    lathe(kit, p, [(0, 0), (0.04, 0), (0.04, 0.012), (0, 0.012)], IRON, sides=12, matrix=at(0.16, 0.0, 0.0))
    pts = [(0.16 + 0.025 * math.cos(k * 0.9), 0.02 + k * 0.008, 0.025 * math.sin(k * 0.9)) for k in range(12)]
    tube(kit, p, pts, 0.003, "nordic_steel", sides=4)
    tube(kit, p, [(0.16, 0.06, 0.0), (0.2, 0.13, -0.06)], 0.009, RUBBER, sides=6)
    tube(kit, p, [(0.2, 0.13, -0.06), (0.22, 0.16, -0.09)], 0.002, "nordic_steel", sides=4)
    tube(kit, p, [(0.0, 0.03, 0.08), (0.05, 0.02, 0.15), (0.16, 0.06, 0.04)], 0.004, RUBBER, sides=4, caps=False)


def part_arm(kit: Kit):
    """An unfinished part: a robot arm's base turned in aluminium, its shoulder joint, one link bolted on and the
    next lying beside it. Static: a part on a bench, nothing running."""
    p = "PartArm"
    lathe(kit, p, [(0, 0), (0.09, 0), (0.09, 0.02), (0.06, 0.03), (0.055, 0.1), (0.0, 0.1)], ALU, sides=20)
    lathe(kit, p, [(0, 0), (0.045, 0), (0.045, 0.09), (0, 0.09)], POWDER, sides=16,
          matrix=Matrix.Translation(v3(-0.045, 0.14, 0.0)) @ Matrix.Rotation(-math.pi / 2, 4, "Z"))
    kit.box(p, (-0.03, 0.1, -0.025), (0.03, 0.14, 0.025), ALU, bevel=0.004, segments=1)
    link = Matrix.Translation(v3(0.0, 0.14, 0.0)) @ Matrix.Rotation(0.5, 4, "Z")
    kit.box(p, (-0.022, 0.0, -0.022), (0.022, 0.26, 0.022), ALU, bevel=0.006, segments=1, matrix=link)
    kit.box(p, (0.12, 0.0, -0.08), (0.34, 0.04, -0.04), ALU, bevel=0.006, segments=1)
    lathe(kit, p, [(0, 0), (0.035, 0), (0.035, 0.05), (0, 0.05)], POWDER, sides=14,
          matrix=Matrix.Translation(v3(0.36, 0.035, -0.06)) @ Matrix.Rotation(math.pi / 2, 4, "X"))
    for k in range(5):
        x = 0.16 + k * 0.03
        lathe(kit, p, [(0, 0), (0.004, 0), (0.004, 0.02), (0.007, 0.02), (0.007, 0.026), (0, 0.026)], "nordic_steel", sides=6,
              matrix=at(x, 0.0, 0.05) @ Matrix.Rotation(math.pi / 2, 4, "Z"))


def part_board(kit: Kit):
    """An unfinished part: a circuit board on standoffs, chips and capacitors on it, a header, a loose cable."""
    p = "PartBoard"
    rng = random.Random(91)
    for x in (-0.11, 0.11):
        for z in (-0.07, 0.07):
            tube(kit, p, [(x, 0.0, z), (x, 0.02, z)], 0.004, BRASS, sides=6)
    kit.box(p, (-0.125, 0.02, -0.085), (0.125, 0.0216, 0.085), "nordic_board", bevel=0)
    for k in range(7):
        x, z = rng.uniform(-0.1, 0.08), rng.uniform(-0.06, 0.05)
        w, d = rng.uniform(0.012, 0.035), rng.uniform(0.012, 0.03)
        kit.box(p, (x, 0.0216, z), (x + w, 0.026, z + d), STEEL, bevel=0)
    for k in range(5):
        x, z = rng.uniform(-0.1, 0.1), rng.uniform(-0.07, 0.07)
        lathe(kit, p, [(0, 0), (0.005, 0), (0.005, 0.016), (0, 0.016)], rng.choice([STEEL, "nordic_copper", ALU]), sides=8,
              matrix=at(x, 0.0216, z))
    kit.box(p, (-0.1, 0.0216, 0.072), (0.05, 0.03, 0.08), STEEL, bevel=0)
    tube(kit, p, [(0.0, 0.03, 0.076), (0.02, 0.025, 0.13), (0.12, 0.004, 0.16), (0.2, 0.004, 0.1)], 0.003, RUBBER, sides=4)


def part_frame(kit: Kit):
    """An unfinished part: an aluminium extrusion frame half put together, corner brackets, loose bolts."""
    p = "PartFrame"
    s, t = 0.3, 0.02
    for lo, hi in (((-s / 2, 0, -s / 2), (s / 2, t, -s / 2 + t)), ((-s / 2, 0, s / 2 - t), (s / 2, t, s / 2)),
                   ((-s / 2, 0, -s / 2), (-s / 2 + t, t, s / 2)), ((s / 2 - t, 0, -s / 2), (s / 2, t, s / 2)),
                   ((-s / 2, t, -s / 2), (-s / 2 + t, s, -s / 2 + t)), ((s / 2 - t, t, -s / 2), (s / 2, s, -s / 2 + t)),
                   ((-s / 2, t, s / 2 - t), (-s / 2 + t, s, s / 2)), ((-s / 2, s - t, -s / 2), (s / 2, s, -s / 2 + t))):
        kit.box(p, lo, hi, ALU, bevel=0.002, segments=1)
    kit.box(p, (0.2, 0.0, -0.1), (0.2 + t, t, 0.2), ALU, bevel=0.002, segments=1)
    for x, z in ((-s / 2 + t, -s / 2 + t), (s / 2 - t - 0.03, -s / 2 + t)):
        kit.box(p, (x, t, z), (x + 0.03, t + 0.03, z + 0.005), "nordic_steel", bevel=0)
    for k in range(4):
        lathe(kit, p, [(0, 0), (0.004, 0), (0.004, 0.025), (0.007, 0.025), (0.007, 0.03), (0, 0.03)], "nordic_steel", sides=6,
              matrix=at(0.24 + k * 0.02, 0.0, 0.12 - k * 0.015) @ Matrix.Rotation(math.pi / 2, 4, "Z"))


def shop_stool(kit: Kit):
    """A workshop stool: a round oak seat on a black steel four-legged frame, 0.62 m."""
    p = "ShopStool"
    lathe(kit, p, [(0, 0.59), (0.16, 0.59), (0.165, 0.605), (0.16, 0.62), (0, 0.62)], OAK, sides=20)
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        tube(kit, p, [(math.cos(a) * 0.2, 0.0, math.sin(a) * 0.2), (math.cos(a) * 0.12, 0.59, math.sin(a) * 0.12)], 0.011, STEEL, sides=6)
    torus(kit, p, (0, 0.2, 0), 0.18, 0.007, STEEL, sides=4, segments=16)
    kit.collide((-0.2, 0.0, -0.2), (0.2, 0.62, 0.2))


# ---- the mail room (07) -------------------------------------------------------------------------------------------

def sorting_desk(kit: Kit):
    """The stamp and sorting desk: oak, a leather blotter, a brass stamp rack with its rubber stamps, an ink pad, a
    letter scale, a pen tray, a spool of twine and a ream of blank paper. 1.3 x 0.62 m; faces -Z."""
    p = "SortingDesk"
    w, d, top = 1.3, 0.62, 0.76
    kit.box(p, (-w / 2, top - 0.035, -d / 2), (w / 2, top, d / 2), OAK, bevel=0.006, segments=2)
    for x in (-w / 2 + 0.05, w / 2 - 0.05):
        for z in (-d / 2 + 0.05, d / 2 - 0.05):
            leg(kit, p, x, z, top - 0.035, 0.045)
    kit.box(p, (w / 2 - 0.5, top - 0.17, -d / 2 + 0.05), (w / 2 - 0.08, top - 0.035, d / 2 - 0.05), OAK, bevel=0.004, segments=1)
    kit.box(p, (w / 2 - 0.47, top - 0.14, -d / 2 + 0.045), (w / 2 - 0.11, top - 0.065, -d / 2 + 0.05), OAK, bevel=0.002, segments=1)
    kit.box(p, (w / 2 - 0.34, top - 0.105, -d / 2 + 0.03), (w / 2 - 0.24, top - 0.095, -d / 2 + 0.045), BRASS, bevel=0)
    kit.box(p, (-0.3, top, -0.2), (0.2, top + 0.004, 0.12), "nordic_leather", bevel=0.002, segments=1)
    # The stamp rack: a brass arc on a foot, six stamps hanging.
    rx, rz = -0.48, 0.16
    lathe(kit, p, [(0, 0), (0.09, 0), (0.09, 0.012), (0, 0.012)], WALNUT, sides=16, matrix=at(rx, top, rz))
    tube(kit, p, [(rx, top + 0.012, rz), (rx, top + 0.2, rz)], 0.006, BRASS, sides=6)
    torus(kit, p, (rx, top + 0.2, rz), 0.07, 0.004, BRASS, sides=4, segments=16)
    for k in range(6):
        a = 2 * math.pi * k / 6
        sx, sz = rx + math.cos(a) * 0.07, rz + math.sin(a) * 0.07
        lathe(kit, p, [(0, 0), (0.012, 0.0), (0.012, 0.05), (0.016, 0.07), (0.012, 0.08), (0, 0.08)], OAK, sides=8,
              matrix=at(sx, top + 0.09, sz))
        kit.box(p, (sx - 0.014, top + 0.08, sz - 0.014), (sx + 0.014, top + 0.09, sz + 0.014), RUBBER, bevel=0)
    kit.box(p, (-0.36, top, -0.27), (-0.24, top + 0.018, -0.18), STEEL, bevel=0.003, segments=1)
    # The letter scale: a brass pan on a column.
    lathe(kit, p, [(0, 0), (0.06, 0), (0.06, 0.015), (0.015, 0.02), (0.012, 0.13), (0.0, 0.13)], BRASS, sides=14, matrix=at(0.42, top, 0.2))
    lathe(kit, p, [(0, 0), (0.08, 0.01), (0.085, 0.02), (0.0, 0.012)], BRASS, sides=18, matrix=at(0.42, top + 0.13, 0.2))
    kit.box(p, (0.15, top, -0.27), (0.38, top + 0.012, -0.21), WALNUT, bevel=0.002, segments=1)
    for k in range(3):
        tube(kit, p, [(0.17 + k * 0.012, top + 0.016, -0.26 + k * 0.004), (0.36 - k * 0.02, top + 0.016, -0.235)], 0.004,
             [BRASS, STEEL, OAK][k], sides=5)
    lathe(kit, p, [(0, 0), (0.035, 0), (0.035, 0.008), (0.028, 0.012), (0.028, 0.05), (0.035, 0.054), (0.035, 0.062), (0, 0.062)],
          "nordic_rope", sides=12, matrix=at(0.48, top, -0.08))
    kit.box(p, (-0.05, top + 0.004, -0.12), (0.16, top + 0.05, 0.03), PAPER, bevel=0.002, segments=1)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, top, d / 2))


def paper_stack(kit: Kit):
    """Reams of blank paper and card, stacked a little askew, bands of kraft round two of them."""
    p = "PaperStack"
    rng = random.Random(101)
    y = 0.0
    for k in range(5):
        t = rng.uniform(0.03, 0.05)
        turn = rng.uniform(-0.08, 0.08)
        place = at(rng.uniform(-0.01, 0.01), y, rng.uniform(-0.01, 0.01), turn)
        kit.box(p, (-0.15, 0.0, -0.105), (0.15, t, 0.105), PAPER if k % 3 else "nordic_kraft", bevel=0.002, segments=1, matrix=place)
        if k in (1, 3):
            kit.box(p, (-0.03, -0.001, -0.106), (0.03, t + 0.001, 0.106), KRAFT, bevel=0, matrix=place)
        y += t


def archive_boxes(kit: Kit):
    """Lidded kraft archive boxes stacked three high, brass label holders and labels on their ends. Faces -Z."""
    p = "ArchiveBoxes"
    rng = random.Random(111)
    y = 0.0
    for k in range(3):
        w, d, h = 0.38, 0.3, rng.choice([0.12, 0.16, 0.2])
        place = at(rng.uniform(-0.015, 0.015), y, rng.uniform(-0.015, 0.015), rng.uniform(-0.04, 0.04))
        kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, h - 0.015, d / 2), KRAFT, bevel=0.003, segments=1, matrix=place)
        kit.box(p, (-w / 2 - 0.004, h - 0.035, -d / 2 - 0.004), (w / 2 + 0.004, h, d / 2 + 0.004), KRAFT, bevel=0.003, segments=1, matrix=place)
        kit.box(p, (-0.06, h * 0.3, -d / 2 - 0.004), (0.06, h * 0.3 + 0.045, -d / 2), BRASS, bevel=0, matrix=place)
        kit.box(p, (-0.052, h * 0.3 + 0.006, -d / 2 - 0.005), (0.052, h * 0.3 + 0.039, -d / 2 - 0.004), PAPER, bevel=0, matrix=place)
        y += h
    kit.collide((-0.2, 0.0, -0.16), (0.2, y, 0.16))


def side_cabinet(kit: Kit):
    """A pale oak sideboard: three drawers over two doors, brass pulls, on a recessed plinth. 1.4 x 0.45 m, 0.82 m
    high; faces -Z."""
    p = "SideCabinet"
    w, d, h = 1.4, 0.45, 0.82
    kit.box(p, (-w / 2 + 0.04, 0.0, -d / 2 + 0.04), (w / 2 - 0.04, 0.08, d / 2), "nordic_soot", bevel=0)
    kit.box(p, (-w / 2, 0.08, -d / 2 + 0.02), (w / 2, h, d / 2), OAK, bevel=0.006, segments=1, wall_run="v")
    for k in range(3):
        x0 = -w / 2 + 0.02 + k * (w - 0.04) / 3
        x1 = x0 + (w - 0.04) / 3 - 0.006
        kit.box(p, (x0, h - 0.2, -d / 2), (x1, h - 0.02, -d / 2 + 0.02), OAK, bevel=0.003, segments=1)
        kit.box(p, ((x0 + x1) / 2 - 0.06, h - 0.1, -d / 2 - 0.012), ((x0 + x1) / 2 + 0.06, h - 0.09, -d / 2), BRASS, bevel=0)
    for k in range(2):
        x0 = -w / 2 + 0.02 + k * (w - 0.04) / 2
        x1 = x0 + (w - 0.04) / 2 - 0.006
        kit.box(p, (x0, 0.1, -d / 2), (x1, h - 0.21, -d / 2 + 0.02), OAK, bevel=0.003, segments=1, wall_run="v")
        xp = x1 - 0.04 if k == 0 else x0 + 0.04
        kit.box(p, (xp - 0.006, h - 0.4, -d / 2 - 0.012), (xp + 0.006, h - 0.28, -d / 2), BRASS, bevel=0)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def library_ladder(kit: Kit, length=3.5):
    """A rolling library ladder of oak: two rails, round rungs, brass hooks at its head (for a rail) and small brass
    wheels at its foot. It stands along +Y, `length` long; lean it by turning it about X."""
    p = "LibraryLadder"
    for x in (-0.22, 0.22):
        kit.box(p, (x - 0.025, 0.04, -0.02), (x + 0.025, length, 0.02), OAK, bevel=0.005, segments=1, wall_run="v")
        lathe(kit, p, [(0, 0), (0.035, 0), (0.035, 0.02), (0, 0.02)], BRASS, sides=12,
              matrix=Matrix.Translation(v3(x, 0.035, 0.0)) @ Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Translation(v3(0, -0.01, 0)))
        tube(kit, p, [(x, length - 0.02, 0.0), (x, length + 0.03, 0.03), (x, length, 0.07), (x, length - 0.05, 0.07)], 0.006, BRASS, sides=5)
    rung = 0.28
    y = 0.26
    while y < length - 0.1:
        tube(kit, p, [(-0.2, y, 0.0), (0.2, y, 0.0)], 0.014, OAK, sides=7)
        y += rung


def library_ladder_tall(kit: Kit):
    library_ladder(kit, 4.45)


def scroll(kit, p, length, radius, place, knobs=True):
    """A rolled scroll lying along X: parchment from the atlas wrapped round, turned walnut ends."""
    import atlas
    from shapes import ATLAS, _face
    part = kit.part(p)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(ATLAS)
    u0, v0, u1, v1 = atlas.strip_rect("parchment")
    sides = 10
    left = [tmp.verts.new((-length / 2, radius * math.cos(2 * math.pi * k / sides), radius * math.sin(2 * math.pi * k / sides))) for k in range(sides)]
    right = [tmp.verts.new((length / 2, radius * math.cos(2 * math.pi * k / sides), radius * math.sin(2 * math.pi * k / sides))) for k in range(sides)]
    for k in range(sides):
        j = (k + 1) % sides
        face = _face(tmp, (left[k], left[j], right[j], right[k]), slot, True)
        face.normal_update()
        mid = (Vector(left[k].co) + Vector(right[j].co)) / 2
        if face.normal.dot(Vector((0, mid.y, mid.z))) < 0:
            face.normal_flip()
        for loop in face.loops:
            co = loop.vert.co
            ring = k if loop.vert in (left[k], right[k]) else k + 1
            loop[tmp_uv].uv = (u0 + (u1 - u0) * (co.x / length + 0.5), v0 + (v1 - v0) * ring / sides)
    for ring_, sign in ((left, -1), (right, 1)):
        face = _face(tmp, ring_, slot, False, Vector((sign, 0, 0)))
        if face:
            for loop in face.loops:
                loop[tmp_uv].uv = (u0 + 0.002, v0 + 0.002)
    kit._merge(part, tmp, tmp_uv, place)
    if knobs:
        for sign in (-1, 1):
            lathe(kit, p, [(0, 0), (radius * 0.35, 0), (radius * 0.35, 0.03), (radius * 0.6, 0.04), (radius * 0.5, 0.06), (0, 0.065)],
                  WALNUT, sides=8, matrix=place @ Matrix.Translation(v3(sign * length / 2, 0, 0)) @ Matrix.Rotation(-sign * math.pi / 2, 4, "Z"))


def basket_scrolls(kit: Kit):
    """A woven basket of rolled maps and scrolls, standing on end (07's corner)."""
    p = "BasketScrolls"
    rng = random.Random(121)
    lathe(kit, p, [(0, 0), (0.15, 0), (0.17, 0.3), (0.175, 0.32), (0.165, 0.32), (0.155, 0.04), (0, 0.04)], "nordic_rope", sides=18)
    for y in (0.08, 0.16, 0.24):
        torus(kit, p, (0, y, 0), 0.16 + y * 0.065, 0.006, KRAFT, sides=4, segments=18)
    for k in range(7):
        a = k * 0.9
        r = 0.06 + (k % 2) * 0.04
        length = rng.uniform(0.5, 0.7)
        tilt = rng.uniform(0.05, 0.2)
        place = (Matrix.Translation(v3(math.cos(a) * r, 0.04 + length / 2, math.sin(a) * r))
                 @ Matrix.Rotation(a, 4, "Y") @ Matrix.Rotation(math.pi / 2 - tilt, 4, "Z"))
        scroll(kit, p, length, rng.uniform(0.025, 0.04), place, knobs=False)
    kit.collide((-0.17, 0.0, -0.17), (0.17, 0.32, 0.17))


# ---- Genesis's library ------------------------------------------------------------------------------------------

def globe(kit: Kit):
    """A library globe: the atlas's old world map on a sphere, a brass meridian ring tilted to the axis, on a walnut
    tripod stand. 1.0 m high."""
    import atlas
    from shapes import ATLAS, _face
    p = "Globe"
    for k in range(3):
        a = 2 * math.pi * k / 3
        tube(kit, p, [(math.cos(a) * 0.26, 0.0, math.sin(a) * 0.26), (math.cos(a) * 0.12, 0.45, math.sin(a) * 0.12),
                      (math.cos(a) * 0.2, 0.62, math.sin(a) * 0.2)], 0.02, WALNUT, sides=6, radii=[0.018, 0.024, 0.02])
    torus(kit, p, (0, 0.3, 0), 0.15, 0.012, WALNUT, sides=5, segments=18)
    torus(kit, p, (0, 0.62, 0), 0.26, 0.018, WALNUT, sides=6, segments=32)
    centre = Vector((0, 0.78, 0))
    radius = 0.22
    tilt = Matrix.Translation(centre) @ Matrix.Rotation(math.radians(23.4), 4, "Z")
    part = kit.part(p)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(ATLAS)
    u0, v0, u1, v1 = atlas.strip_rect("globe")
    rings, segs = 14, 28
    verts = [[tmp.verts.new((radius * math.sin(math.pi * i / rings) * math.cos(2 * math.pi * j / segs),
                             radius * math.cos(math.pi * i / rings),
                             -radius * math.sin(math.pi * i / rings) * math.sin(2 * math.pi * j / segs))) for j in range(segs + 1)]
             for i in range(rings + 1)]
    for i in range(rings):
        for j in range(segs):
            quad = (verts[i][j], verts[i + 1][j], verts[i + 1][j + 1], verts[i][j + 1])
            face = _face(tmp, quad if i not in (0, rings - 1) else quad, slot, True)
            if face is None:
                continue
            face.normal_update()
            if face.normal.dot(face.calc_center_median()) < 0:
                face.normal_flip()
            for loop in face.loops:
                for ii in (i, i + 1):
                    for jj in (j, j + 1):
                        if verts[ii][jj] is loop.vert:
                            loop[tmp_uv].uv = (u0 + (u1 - u0) * jj / segs, v1 - (v1 - v0) * ii / rings)
    kit._merge(part, tmp, tmp_uv, tilt)
    pts = [(0.245 * math.sin(2 * math.pi * k / 32), 0.245 * math.cos(2 * math.pi * k / 32), 0.0) for k in range(32)]
    tube(kit, p, [tilt @ Vector(q) for q in pts], 0.008, BRASS, sides=4, closed=True)
    tube(kit, p, [tilt @ Vector((0, -0.27, 0)), tilt @ Vector((0, 0.27, 0))], 0.006, BRASS, sides=5)
    kit.collide((-0.28, 0.0, -0.28), (0.28, 1.0, 0.28))


def armillary(kit: Kit):
    """An armillary sphere: brass rings (the meridian, the equator, the ecliptic, two colures) round a small globe,
    on a turned walnut stand. 1.25 m."""
    p = "Armillary"
    lathe(kit, p, [(0, 0), (0.2, 0), (0.2, 0.04), (0.06, 0.07), (0.035, 0.12), (0.03, 0.75), (0.045, 0.78), (0.02, 0.82), (0, 0.82)],
          WALNUT, sides=16)
    centre = Vector((0, 1.06, 0))
    for k, (axis, angle, r) in enumerate((("X", math.pi / 2, 0.24), ("Z", math.pi / 2, 0.24), ("X", math.pi / 2 + 0.41, 0.235),
                                          ("Y", 0.0, 0.25), ("Y", math.pi / 2, 0.22))):
        ring = Matrix.Translation(centre) @ Matrix.Rotation(angle, 4, axis)
        if k == 4:
            ring = Matrix.Translation(centre) @ Matrix.Rotation(math.pi / 4, 4, "Y") @ Matrix.Rotation(math.pi / 2, 4, "X")
        pts = [ring @ Vector((r * math.cos(2 * math.pi * j / 36), 0.0, r * math.sin(2 * math.pi * j / 36))) for j in range(36)]
        tube(kit, p, pts, 0.008 if k < 3 else 0.006, BRASS, sides=4, closed=True)
    tube(kit, p, [(0, 0.8, 0), (0, 1.32, 0)], 0.006, BRASS, sides=5)
    lathe(kit, p, [(0, -0.05), (0.035, -0.035), (0.05, 0.0), (0.035, 0.035), (0, 0.05)], "nordic_stoneware", sides=12,
          matrix=Matrix.Translation(centre))
    kit.collide((-0.25, 0.0, -0.25), (0.25, 1.32, 0.25))


def candle(kit, p, x, y, z, h, r=0.011, lit=True):
    lathe(kit, p, [(0, 0), (r, 0), (r, h), (r * 0.6, h + 0.003), (0, h + 0.003)], "nordic_wax", sides=8, matrix=at(x, y, z))
    if lit:
        lathe(kit, p, [(0, 0.004), (0.008, 0.016), (0.006, 0.034), (0, 0.058)], "nordic_flame", sides=6, matrix=at(x, y + h, z))


def candelabra(kit: Kit):
    """A brass candelabra: three arms on a turned stem, three tall candles lit; the light at Marker_Light."""
    p = "Candelabra"
    lathe(kit, p, [(0, 0), (0.08, 0), (0.08, 0.012), (0.03, 0.03), (0.015, 0.06), (0.025, 0.1), (0.012, 0.13), (0.012, 0.3), (0, 0.3)],
          BRASS, sides=14)
    for k, x in enumerate((-0.13, 0.13)):
        tube(kit, p, [(0, 0.24, 0), (x * 0.6, 0.22, 0), (x, 0.27, 0), (x, 0.31, 0)], 0.007, BRASS, sides=6)
        lathe(kit, p, [(0, 0), (0.022, 0), (0.025, 0.02), (0, 0.02)], BRASS, sides=10, matrix=at(x, 0.31, 0))
        candle(kit, p, x, 0.33, 0, 0.16)
    lathe(kit, p, [(0, 0), (0.022, 0), (0.025, 0.02), (0, 0.02)], BRASS, sides=10, matrix=at(0, 0.3, 0))
    candle(kit, p, 0, 0.32, 0, 0.2)
    kit.marker("Marker_Light", (0.0, 0.58, 0.0))


def brass_lamp(kit: Kit):
    """A brass reading lamp: a round foot, an arm, a deep cone shade lit warm inside; the bulb at Marker_Light."""
    p = "BrassLamp"
    lathe(kit, p, [(0, 0), (0.09, 0), (0.09, 0.02), (0.02, 0.03), (0, 0.03)], BRASS, sides=18)
    tube(kit, p, [(0, 0.03, 0), (0.0, 0.36, 0.0), (0.0, 0.42, -0.08)], 0.008, BRASS, sides=6)
    shade = Matrix.Translation(v3(0, 0.42, -0.12)) @ Matrix.Rotation(0.6, 4, "X")
    lathe(kit, p, [(0.09, -0.06), (0.02, 0.06)], BRASS, sides=18, matrix=shade)
    lathe(kit, p, [(0.019, 0.058), (0.088, -0.059)], SHADE, sides=18, matrix=shade)
    kit.marker("Marker_Light", (0.0, 0.38, -0.15))


def candles(kit: Kit):
    """Three pillar candles on a round brass tray, lit; the light at Marker_Light."""
    p = "Candles"
    lathe(kit, p, [(0, 0), (0.12, 0), (0.125, 0.012), (0.115, 0.014), (0, 0.006)], BRASS, sides=20)
    for x, z, h, r in ((-0.05, -0.02, 0.16, 0.035), (0.04, -0.03, 0.11, 0.03), (0.0, 0.05, 0.07, 0.032)):
        candle(kit, p, x, 0.008, z, h, r)
    kit.marker("Marker_Light", (0.0, 0.2, 0.0))


def scrolls(kit: Kit):
    """Two scrolls lying on a table, one partly unrolled under a brass weight."""
    p = "Scrolls"
    scroll(kit, p, 0.42, 0.032, at(0.0, 0.032, 0.0, 0.15))
    scroll(kit, p, 0.36, 0.026, at(0.04, 0.026, 0.12, -0.25))
    import atlas
    from shapes import _quad_uv, ATLAS
    part = kit.part(p)
    tmp, tmp_uv = kit._scratch()
    u0, v0, u1, v1 = atlas.strip_rect("parchment")
    _quad_uv(tmp, tmp_uv, part.slot(ATLAS), [(-0.18, 0.002, -0.26), (0.18, 0.002, -0.26), (0.18, 0.002, -0.04), (-0.18, 0.002, -0.04)],
             [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], Vector((0, 1, 0)))
    kit._merge(part, tmp, tmp_uv, at(-0.05, 0.0, 0.0, 0.15))
    scroll(kit, p, 0.4, 0.022, at(-0.05, 0.022, -0.27, 0.15), knobs=True)
    lathe(kit, p, [(0, 0), (0.03, 0), (0.03, 0.03), (0.012, 0.04), (0.012, 0.06), (0.018, 0.07), (0, 0.075)], BRASS, sides=12,
          matrix=at(0.05, 0.002, -0.12))


def book_stack_tall(kit: Kit):
    """Five old books lying in a stack, the biggest at the bottom."""
    stack_books(kit, "Books", random.Random(131), at(0, 0, 0), 5, size=(0.3, 0.22))


MODELS = {
    "sofa": {"build": sofa, "group": "lodge"},
    "sofa_dark": {"build": sofa_dark, "group": "lodge"},
    "armchair": {"build": armchair, "group": "lodge"},
    "lounge_chair": {"build": lounge_chair, "group": "lodge"},
    "coffee_table": {"build": coffee_table, "group": "lodge"},
    "rug": {"build": rug, "group": "lodge"},
    "bookshelf": {"build": bookshelf, "group": "lodge"},
    "dining_table": {"build": dining_table, "group": "lodge"},
    "dining_chair": {"build": dining_chair, "group": "lodge"},
    "kitchen_island": {"build": kitchen_island, "group": "lodge"},
    "kitchen_counter": {"build": kitchen_counter, "group": "lodge"},
    "bar_stool": {"build": bar_stool, "group": "lodge"},
    "plant_tree": {"build": plant_tree, "group": "lodge"},
    "plant_floor": {"build": plant_floor, "group": "lodge"},
    "plant_pot": {"build": plant_pot, "group": "lodge"},
    "floor_lamp": {"build": floor_lamp, "group": "lodge", "light": True},
    "table_lamp": {"build": table_lamp, "group": "lodge", "light": True},
    "vase_branches": {"build": vase_branches, "group": "lodge"},
    "bowl": {"build": bowl, "group": "lodge"},
    "book_stack": {"build": book_stack, "group": "lodge"},
    "parts_shelf": {"build": parts_shelf, "group": "workshop"},
    "pegboard": {"build": pegboard, "group": "workshop"},
    "parts_bins": {"build": parts_bins, "group": "workshop"},
    "spools": {"build": spools, "group": "workshop"},
    "tool_chest": {"build": tool_chest, "group": "workshop"},
    "cable_tray": {"build": cable_tray, "group": "workshop"},
    "bench_instrument": {"build": bench_instrument, "group": "workshop"},
    "microscope": {"build": microscope, "group": "workshop"},
    "printer_3d": {"build": printer_3d, "group": "workshop"},
    "vise": {"build": vise, "group": "workshop"},
    "soldering_station": {"build": soldering_station, "group": "workshop"},
    "part_arm": {"build": part_arm, "group": "workshop"},
    "part_board": {"build": part_board, "group": "workshop"},
    "part_frame": {"build": part_frame, "group": "workshop"},
    "shop_stool": {"build": shop_stool, "group": "workshop"},
    "sorting_desk": {"build": sorting_desk, "group": "mail"},
    "side_cabinet": {"build": side_cabinet, "group": "mail"},
    "archive_boxes": {"build": archive_boxes, "group": "mail"},
    "paper_stack": {"build": paper_stack, "group": "mail"},
    "library_ladder": {"build": library_ladder, "group": "mail"},
    "basket_scrolls": {"build": basket_scrolls, "group": "mail"},
    "globe": {"build": globe, "group": "library"},
    "armillary": {"build": armillary, "group": "library"},
    "candelabra": {"build": candelabra, "group": "library", "light": True},
    "brass_lamp": {"build": brass_lamp, "group": "library", "light": True},
    "candles": {"build": candles, "group": "library", "light": True},
    "scrolls": {"build": scrolls, "group": "library"},
    "book_stack_tall": {"build": book_stack_tall, "group": "library"},
    "library_ladder_tall": {"build": library_ladder_tall, "group": "library"},
}
