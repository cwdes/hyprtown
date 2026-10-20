"""The council hall's furniture (DECISIONS 191; scripts/nordic/interiors/council_hall.gd). Procedural, our own: no
downloads. Each prop's front faces -Z (where you sit, a desk's reading side), its origin at the centre of its footprint
on the floor, or for the hanging lamp at its ring's middle.

    council_chair        the members' chair: a klismos in pale oak, its sabre legs curving out front and back, a broad
                         back rail bent round the sitter, a leather cushion on a webbed seat. The seat at 0.46 m
    council_chair_owner  the owner's chair at the head of the table, of the same family and told from it at a glance:
                         walnut, a taller and broader back rail with a bronze roundel, arms sweeping forward from the
                         back to the front legs, a deeper cushion
    council_table        the round table, 3 m across: a walnut top, a marble roundel at its middle in
                         a bronze ring, a small bronze disc before each of its seven places (the owner's at +Z), on a
                         round pedestal of honed concrete that flares under the top
    council_lectern      a reading desk in oak on a cross foot: a sloping top with a book rail, an open book on it
    council_lamp         the ring lamp over the table: a bronze hoop of twelve small lamp cups, each with a warm glass,
                         hung on three rods from the lantern's ceiling 4.1 m over it (Marker_Light at its middle)
    council_tripod       a bronze lampstand, after the Greek lampadarion: three legs on paw feet, a slender shaft with
                         two rings, a lamp bowl at the top with its flame (Marker_Light over it)
"""
from __future__ import annotations

import math

from mathutils import Matrix

from nordic_kit import Kit, v3
from shapes import at, lathe, pillow, torus, tube

OAK = "nordic_oak"
WALNUT = "nordic_walnut"
LEATHER = "nordic_leather"
BRONZE = "nordic_bronze"
MARBLE = "nordic_marble"
FLOOR = "nordic_concrete_floor"
PAPER = "nordic_paper"
LANTERN = "nordic_lantern"
FLAME = "nordic_flame"

# The table's places: seven round it, the first (the owner's) at +Z, then clockwise seen from above.
PLACES = 7
TABLE_R = 1.5
TABLE_TOP = 0.75


def _klismos(kit: Kit, p, wood, w, seat, back_top, rail, arms=False, roundel=False):
    """A klismos: sabre legs curving out front and back, the back legs rising on into the stiles that carry a broad
    rail bent round the sitter; a seat frame with a leather cushion. w: the seat's width; seat: its frame's top;
    back_top: the rail's top; rail: the rail's height."""
    half = w / 2
    leg = 0.021
    for sx in (-1.0, 1.0):
        x = sx * (half - 0.03)
        # The front leg: from the seat's front corner curving forward and out to its foot.
        front = [(x, seat, -0.22), (x + sx * 0.005, seat - 0.12, -0.245), (x + sx * 0.015, seat - 0.27, -0.29),
                 (x + sx * 0.03, 0.0, -0.36)]
        tube(kit, p, front, leg, wood, sides=8, radii=[leg, leg * 0.95, leg * 0.85, leg * 0.7])
        # The back leg and stile: from its foot curving back and up through the seat's back corner, leaning back.
        stile = [(x + sx * 0.03, 0.0, 0.37), (x + sx * 0.015, seat - 0.28, 0.29), (x + sx * 0.004, seat - 0.12, 0.235),
                 (x, seat, 0.215), (x, seat + 0.16, 0.235), (x, back_top - rail * 0.5, 0.285)]
        tube(kit, p, stile, leg, wood, sides=8, radii=[leg * 0.7, leg * 0.85, leg * 0.95, leg, leg, leg * 0.9])
    # The seat frame.
    for z in (-0.22, 0.215):
        kit.beam(p, (-half + 0.02, seat - 0.025, z), (half - 0.02, seat - 0.025, z), 0.032, 0.05, wood, bevel=0.006)
    for sx in (-1.0, 1.0):
        x = sx * (half - 0.03)
        kit.beam(p, (x, seat - 0.025, -0.22), (x, seat - 0.025, 0.215), 0.03, 0.05, wood, bevel=0.006)
    # The cushion on its webbing.
    pillow(kit, p, (-half + 0.01, seat - 0.005, -0.25), (half - 0.01, seat + 0.05, 0.225), LEATHER, 0.025,
           (0.0, 0.01, 0.0), cuts=4)
    # The back rail: a board bent round the sitter (its ends come forward), leaning back with the stiles.
    radius = 0.62
    span = math.asin((half + 0.06) / radius)
    pieces = 14
    centre = v3(0.0, back_top - rail, 0.3 - radius)
    lean = Matrix.Translation(centre) @ Matrix.Rotation(0.12, 4, "X")
    for k in range(pieces):
        a0 = -span + 2 * span * k / pieces
        a1 = -span + 2 * span * (k + 1) / pieces
        x0, z0 = math.sin(a0) * radius, math.cos(a0) * radius
        x1, z1 = math.sin(a1) * radius, math.cos(a1) * radius
        frame = Matrix.Translation(v3(x0, 0.0, z0)) @ Matrix.Rotation((a0 + a1) / 2, 4, "Y")
        kit.box(p, (0.0, 0.0, -0.012), (math.hypot(x1 - x0, z1 - z0) + 0.001, rail, 0.012), wood, bevel=0.0,
                matrix=lean @ frame)
    if roundel:
        # A bronze roundel on the rail's back, at its middle: a disc in a ring.
        mid = lean @ v3(0.0, rail / 2, radius + 0.013)
        face = Matrix.Translation(mid) @ Matrix.Rotation(0.12, 4, "X") @ Matrix.Rotation(math.pi / 2, 4, "X")
        lathe(kit, p, [(0.0, 0.0), (0.05, 0.0), (0.055, 0.006), (0.045, 0.01), (0.0, 0.011)], BRONZE, sides=20,
              matrix=face)
    if arms:
        for sx in (-1.0, 1.0):
            x = sx * (half + 0.01)
            arm = [(x, back_top - rail - 0.02, 0.27), (x, seat + 0.22, 0.12), (x, seat + 0.22, -0.08),
                   (x + sx * 0.01, seat + 0.18, -0.2), (x - sx * 0.01, seat + 0.03, -0.215)]
            tube(kit, p, arm, 0.019, wood, sides=8, radii=[0.016, 0.02, 0.021, 0.019, 0.017])


def council_chair(kit: Kit):
    """The members' klismos in pale oak, a leather cushion. Faces -Z."""
    p = "CouncilChair"
    _klismos(kit, p, OAK, 0.5, 0.44, 0.84, 0.15)
    kit.collide((-0.27, 0.0, -0.37), (0.27, 0.5, 0.3))
    kit.collide((-0.28, 0.5, 0.2), (0.28, 0.84, 0.36))


def council_chair_owner(kit: Kit):
    """The owner's klismos at the head of the table: walnut, a taller, broader back rail with a bronze roundel, arms.
    Faces -Z."""
    p = "OwnerChair"
    _klismos(kit, p, WALNUT, 0.58, 0.45, 0.98, 0.22, arms=True, roundel=True)
    kit.collide((-0.32, 0.0, -0.38), (0.32, 0.5, 0.3))
    kit.collide((-0.33, 0.5, 0.2), (0.33, 0.98, 0.38))


def _circle(radius: float, sides: int):
    return [(radius * math.cos(2 * math.pi * k / sides), radius * math.sin(2 * math.pi * k / sides)) for k in range(sides)]


def council_table(kit: Kit):
    """The round table: oak top, walnut edge, a marble roundel in bronze at its middle, a bronze disc before each
    place, on a round pedestal of honed concrete. The owner's place at +Z."""
    p = "CouncilTable"
    top0, top1 = TABLE_TOP - 0.05, TABLE_TOP
    sides = 72
    # The top: an oak field (its planks straight across, as a box's top is mapped), a walnut edge band round it,
    # its underside chamfered in.
    kit.prism(p, _circle(TABLE_R - 0.06, sides), "y", top1 - 0.03, top1, WALNUT, floor_run="x")
    lathe(kit, p, [(TABLE_R - 0.06, top1), (TABLE_R - 0.005, top1), (TABLE_R, top1 - 0.008), (TABLE_R, top0 + 0.012),
                   (TABLE_R - 0.03, top0), (TABLE_R - 0.12, top0)], WALNUT, sides=sides)
    kit.prism(p, _circle(TABLE_R - 0.12, sides), "y", top0, top0 + 0.01, WALNUT, floor_run="x")
    # The roundel: marble in a bronze ring, a hair proud of the oak.
    kit.prism(p, _circle(0.4, sides), "y", top1, top1 + 0.002, MARBLE)
    lathe(kit, p, [(0.4, top1 + 0.002), (0.4, top1 + 0.003), (0.44, top1 + 0.003), (0.44, top1)], BRONZE, sides=sides)
    # A bronze disc before each place.
    for k in range(PLACES):
        theta = math.radians(180.0 + 360.0 * k / PLACES)
        x, z = math.sin(theta) * (TABLE_R - 0.2), -math.cos(theta) * (TABLE_R - 0.2)
        lathe(kit, p, [(0.0, top1 + 0.002), (0.045, top1 + 0.002), (0.05, top1)], BRONZE, sides=16,
              matrix=Matrix.Translation(v3(x, 0.0, z)))
    # The pedestal: a low plinth, a drum, flaring under the top.
    lathe(kit, p, [(0.0, 0.0), (0.72, 0.0), (0.72, 0.05), (0.6, 0.07), (0.5, 0.08), (0.48, 0.5), (0.52, 0.6),
                   (0.75, top0 - 0.02), (0.75, top0), (0.0, top0)], FLOOR, sides=48)


def council_lectern(kit: Kit):
    """A reading desk in oak on a cross foot, its sloping top toward the reader (-Z), a book rail, an open book."""
    p = "Lectern"
    for a in (0.0, math.pi / 2):
        rot = Matrix.Rotation(a, 4, "Y")
        kit.box(p, (-0.26, 0.0, -0.035), (0.26, 0.06, 0.035), OAK, bevel=0.008, segments=1, matrix=rot)
    kit.box(p, (-0.045, 0.06, -0.045), (0.045, 1.0, 0.045), OAK, bevel=0.008, segments=1)
    slope = Matrix.Translation(v3(0.0, 1.06, 0.0)) @ Matrix.Rotation(-0.3, 4, "X")
    kit.box(p, (-0.3, -0.06, -0.22), (0.3, 0.0, 0.22), OAK, bevel=0.008, segments=1, matrix=slope)
    kit.box(p, (-0.3, 0.0, -0.235), (0.3, 0.035, -0.215), OAK, bevel=0.004, segments=1, matrix=slope)
    # The open book: two leaves fanned up from the gutter on a leather cover.
    kit.box(p, (-0.26, 0.0, -0.17), (0.26, 0.012, 0.17), LEATHER, bevel=0.003, segments=1, matrix=slope)
    for sx in (-1.0, 1.0):
        leaf = slope @ Matrix.Translation(v3(0.0, 0.012, 0.0)) @ Matrix.Rotation(sx * -0.07, 4, "Z")
        x0, x1 = sorted((sx * 0.004, sx * 0.24))
        kit.box(p, (x0, 0.0, -0.16), (x1, 0.022, 0.16), PAPER, bevel=0.002, segments=1, matrix=leaf)
    kit.collide((-0.3, 0.0, -0.3), (0.3, 1.2, 0.3))


def council_lamp(kit: Kit):
    """The ring lamp: a bronze hoop of twelve lamp cups with warm glass, hung on three rods to a ceiling rose 4.1 m up.
    Its origin at the hoop's middle."""
    p = "CouncilLamp"
    hoop = 0.95
    torus(kit, p, (0.0, 0.0, 0.0), hoop, 0.022, BRONZE, sides=8, segments=48)
    torus(kit, p, (0.0, -0.05, 0.0), hoop, 0.012, BRONZE, sides=6, segments=48)
    for k in range(12):
        a = 2 * math.pi * k / 12
        x, z = math.cos(a) * hoop, math.sin(a) * hoop
        lathe(kit, p, [(0.0, -0.07), (0.03, -0.065), (0.05, -0.02), (0.052, 0.02), (0.0, 0.02)], BRONZE, sides=12,
              matrix=Matrix.Translation(v3(x, 0.0, z)))
        lathe(kit, p, [(0.0, 0.02), (0.035, 0.02), (0.02, 0.07), (0.0, 0.075)], LANTERN, sides=10,
              matrix=Matrix.Translation(v3(x, 0.0, z)))
    rise = 4.1
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 6
        tube(kit, p, [(math.cos(a) * hoop, 0.0, math.sin(a) * hoop), (0.0, rise - 0.08, 0.0)], 0.006, BRONZE, sides=5)
    lathe(kit, p, [(0.0, rise - 0.1), (0.04, rise - 0.1), (0.09, rise - 0.02), (0.09, rise), (0.0, rise)], BRONZE, sides=16)
    kit.marker("Marker_Light", (0.0, 0.0, 0.0))


def council_tripod(kit: Kit):
    """A bronze lampstand: three legs on paw feet, a slender shaft with two rings, a bowl with its flame at 1.45 m."""
    p = "Tripod"
    for k in range(3):
        a = 2 * math.pi * k / 3
        foot = (math.cos(a) * 0.22, 0.03, math.sin(a) * 0.22)
        knee = (math.cos(a) * 0.17, 0.16, math.sin(a) * 0.17)
        tube(kit, p, [foot, knee, (math.cos(a) * 0.05, 0.3, math.sin(a) * 0.05), (0.0, 0.36, 0.0)], 0.014, BRONZE,
             sides=6, radii=[0.02, 0.015, 0.013, 0.012])
        lathe(kit, p, [(0.0, 0.0), (0.03, 0.0), (0.032, 0.02), (0.02, 0.04), (0.0, 0.045)], BRONZE, sides=8,
              matrix=Matrix.Translation(v3(foot[0], 0.0, foot[2])))
    lathe(kit, p, [(0.0, 0.34), (0.03, 0.34), (0.022, 0.42), (0.016, 0.8), (0.03, 0.82), (0.03, 0.85), (0.015, 0.87),
                   (0.013, 1.3), (0.035, 1.33), (0.04, 1.36), (0.02, 1.38), (0.06, 1.4), (0.11, 1.44), (0.115, 1.46),
                   (0.09, 1.455), (0.0, 1.45)], BRONZE, sides=16)
    lathe(kit, p, [(0.0, 1.45), (0.06, 1.45), (0.0, 1.47)], "nordic_soot", sides=12, smooth=False)
    lathe(kit, p, [(0.0, 1.455), (0.025, 1.47), (0.012, 1.52), (0.0, 1.56)], FLAME, sides=8)
    kit.marker("Marker_Light", (0.0, 1.6, 0.0))
    kit.collide((-0.2, 0.0, -0.2), (0.2, 1.5, 0.2))


MODELS = {
    "council_chair": {"build": council_chair, "group": "council"},
    "council_chair_owner": {"build": council_chair_owner, "group": "council"},
    "council_table": {"build": council_table, "group": "council"},
    "council_lectern": {"build": council_lectern, "group": "council"},
    "council_lamp": {"build": council_lamp, "group": "council"},
    "council_tripod": {"build": council_tripod, "group": "council"},
}
