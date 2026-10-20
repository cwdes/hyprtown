"""By the water: the jetty and the boat (docs/reference/nordic/round2/06_correspondent_jetty.jpg).

jetty  3 x 20 m of weathered decking on round piles, deck top at y = 0, running along Z: the shore end at +Z,
       the sea end at -Z. Built as the boardwalks are: the boards' ends over a slim fascia, the stringers and the
       bents every 2.5 m set back in the deck's shadow on piles under the outer stringers; mooring piles at the sea
       end and halfway out stand at the deck's edge and up past it; four galvanised cleats on the edges and a steel ladder down at the sea end. Marker_Boat is
       where the boat lies alongside, at the suggested water level (0.8 m under the deck).
boat   a small clinker-built boat, 5 m long, tarred dark, its middle under a canvas cover on a ridge pole. The
       origin is on the waterline, the bow towards -Z.
"""
from __future__ import annotations

import math

import bmesh
from mathutils import Vector

from nordic_kit import Kit

DECK = "nordic_deck"
POST = "nordic_timber_black"
STEEL = "nordic_steel"
HULL = "nordic_boat_wood"
CANVAS = "nordic_canvas"

WATER = -0.8
# Built as the boardwalks are (nordic_paths.py, DECISIONS 92): the boards' ends over a slim fascia (about 9 cm of edge
# in all), the stringers and bents that carry them set back SET_BACK under the deck in its shadow, the piles under
# the outer stringers. Only the four mooring piles stand at the deck's edge, notched into it and up past it.
SET_BACK = 0.32
FASCIA_T = 0.022
FASCIA_H = 0.06
FASCIA_IN = 0.01
BOARD_T = 0.032


def jetty(kit: Kit):
    j = "Jetty"
    half, length = 1.5, 20.0
    z0, z1 = -length / 2, length / 2
    kit.boards(j, -half, half, z0, z1, 0.0, along="x", lengths=(2 * half, 2 * half), stagger=False)
    stringers = (-(half - SET_BACK), -0.4, 0.4, half - SET_BACK)
    for x in stringers:
        kit.box(j, (x - 0.035, -0.252, z0), (x + 0.035, -BOARD_T, z1), POST, bevel=0.006, segments=1, floor_run="z",
                wall_run="h")
    # The fascia: a slim board under the boards' ends, on blocks from the outer stringers every metre; across the sea
    # end too.
    for sign in (-1.0, 1.0):
        outer = sign * (half - FASCIA_IN)
        inner = outer - sign * FASCIA_T
        kit.box(j, (min(outer, inner), -BOARD_T - FASCIA_H, z0 + FASCIA_IN), (max(outer, inner), -BOARD_T, z1), DECK,
                bevel=0.004, segments=1, floor_run="z", wall_run="h")
        stringer = sign * (half - SET_BACK + 0.035)
        z = z0 + 0.5
        while z < z1:
            kit.box(j, (min(stringer, inner), -BOARD_T - FASCIA_H + 0.01, z - 0.03), (max(stringer, inner), -BOARD_T, z + 0.03),
                    POST, bevel=0.0, segments=1)
            z += 1.0
    kit.box(j, (-half + FASCIA_IN, -BOARD_T - FASCIA_H, z0 + FASCIA_IN), (half - FASCIA_IN, -BOARD_T, z0 + FASCIA_IN + FASCIA_T),
            DECK, bevel=0.004, segments=1, floor_run="x", wall_run="h")
    # Bents every 2.5 m: a bearer under the stringers, short of the fascia, on a pile under each outer stringer.
    bents = [z0 + 0.25] + [z0 + 2.5 * k for k in range(1, 8)] + [z1 - 0.25]
    reach = half - SET_BACK + 0.1
    for k, z in enumerate(bents):
        kit.box(j, (-reach, -0.44, z - 0.08), (reach, -0.252, z + 0.08), POST, bevel=0.008, segments=1)
        for x in (stringers[0], stringers[-1]):
            kit.post(j, (x, -3.4, z), (x, -0.44, z), 0.11, POST, sides=10)
        # The mooring piles (at the sea end and halfway out): at the deck's edge, notched into it, up past it.
        if k == 0 or z == z0 + 5.0:
            for x in (-half - 0.05, half + 0.05):
                kit.post(j, (x, -3.4, z), (x, 0.9, z), 0.13, POST, sides=10)
                kit.collide((x - 0.13, 0.0, z - 0.13), (x + 0.13, 0.9, z + 0.13))
    for z in (z0 + 1.5, z0 + 6.5):
        for x in (-half + 0.12, half - 0.12):
            cleat(kit, x, z)
    # A ladder down from the sea end.
    for x in (0.55, 0.95):
        kit.post(j, (x, 0.35, z0 - 0.06), (x, -2.2, z0 - 0.06), 0.022, STEEL, sides=8)
        kit.post(j, (x, 0.35, z0 - 0.06), (x, 0.35, z0 + 0.25), 0.022, STEEL, sides=8)
    for k in range(8):
        y = 0.0 - 0.3 * k - 0.1
        kit.post(j, (0.55, y, z0 - 0.06), (0.95, y, z0 - 0.06), 0.016, STEEL, sides=6)
    kit.collide((-half, -0.2, z0), (half, 0.0, z1))
    kit.marker("Marker_ShoreEnd", (0, 0, z1), math.pi)
    kit.marker("Marker_SeaEnd", (0, 0, z0), 0.0)
    kit.marker("Marker_Boat", (half + 1.15, WATER, z0 + 4.0), 0.0)


def cleat(kit: Kit, x, z):
    c = "Jetty"
    kit.box(c, (x - 0.04, 0.0, z - 0.11), (x + 0.04, 0.03, z + 0.11), STEEL, bevel=0.006, segments=1)
    for dz in (-0.05, 0.05):
        kit.box(c, (x - 0.022, 0.03, z + dz - 0.02), (x + 0.022, 0.08, z + dz + 0.02), STEEL, bevel=0.006, segments=1)
    kit.box(c, (x - 0.025, 0.08, z - 0.16), (x + 0.025, 0.11, z + 0.16), STEEL, bevel=0.01, segments=2, floor_run="z")


# ---- the boat --------------------------------------------------------------------------------------------

LENGTH = 5.0
BEAM = 0.82          # half-beam amidships
STRAKES = 6
LAP = 0.014          # how far each strake stands out over the one below


def half_beam(t):
    return BEAM * max(0.0, 1.0 - abs(t) ** 2.3) ** 0.55


def keel_y(t):
    return -0.34 + 0.24 * abs(t) ** 3


def sheer_y(t):
    return 0.42 + 0.3 * t * t


def section_point(t, a):
    """A point on the hull at length fraction t (-1 bow .. 1 stern) and girth fraction a (0 keel .. 1 sheer)."""
    b, k, s = half_beam(t), keel_y(t), sheer_y(t)
    angle = a * math.pi / 2
    x = b * math.sin(angle) ** 0.85
    y = k + (s - k) * (1.0 - math.cos(angle)) ** 0.9
    return Vector((x, y))


def section_normal(t, a):
    p0, p1 = section_point(t, max(0.0, a - 0.01)), section_point(t, min(1.0, a + 0.01))
    tangent = (p1 - p0).normalized()
    return Vector((tangent.y, -tangent.x))


def hull(kit: Kit):
    """The clinker hull: outer strakes (each lapping over the one below), a smooth inside, a gunwale cap."""
    part = kit.part("Boat")
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    count = 30
    ts = [-0.993 + 1.986 * i / count for i in range(count + 1)]

    def ring(t, inner):
        z = t * LENGTH / 2
        side = []
        if inner:
            for i in range(13):
                a = i / 12
                p = section_point(t, a) - section_normal(t, a) * 0.025
                side.append(p)
        else:
            for k in range(STRAKES):
                a0, a1 = k / STRAKES, (k + 1) / STRAKES
                side.append(section_point(t, a0) + section_normal(t, a0) * LAP)
                side.append(section_point(t, a1))
        port = [Vector((-p.x, p.y)) for p in reversed(side[1:])]
        return [bm.verts.new((p.x, p.y, z)) for p in port + side]

    outer = [ring(t, False) for t in ts]
    inner = [ring(t, True) for t in ts]
    slot = part.slot(HULL)

    def strip(r0, r1, flip):
        for i in range(len(r0) - 1):
            quad = (r0[i], r0[i + 1], r1[i + 1], r1[i])
            try:
                face = bm.faces.new(tuple(reversed(quad)) if flip else quad)
            except ValueError:
                continue
            face.material_index = slot
            face.smooth = True

    for r0, r1 in zip(outer, outer[1:]):
        strip(r0, r1, False)
    for r0, r1 in zip(inner, inner[1:]):
        strip(r0, r1, True)
    # Gunwale caps (outer top edge to inner top edge, both sides), facing up.
    for r_out, r_in, r_out1, r_in1 in zip(outer, inner, outer[1:], inner[1:]):
        for quad in ((r_out[-1], r_out1[-1], r_in1[-1], r_in[-1]), (r_in[0], r_in1[0], r_out1[0], r_out[0])):
            face = bm.faces.new(quad)
            face.material_index = slot
            face.normal_update()
            if face.normal.y < 0:
                face.normal_flip()
    # Close each end (the outer ring down one side, the inner ring back), facing out along the boat.
    for r_out, r_in, sign in ((outer[0], inner[0], -1.0), (outer[-1], inner[-1], 1.0)):
        try:
            face = bm.faces.new(r_out + list(reversed(r_in)))
        except ValueError:
            continue
        face.material_index = slot
        face.normal_update()
        if face.normal.z * sign < 0:
            face.normal_flip()
    tile = kit.specs[HULL]["tile"]
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            girth = co.y + abs(co.x) * 0.8
            loop[uv].uv = (co.z / tile, girth / tile)
    kit._merge(part, bm, uv)


def boat(kit: Kit):
    hull(kit)
    # A slim rubbing strake of black timber along each side just under the cover's edge: the hull's top reads as one
    # crisp line with a shadow under it (as the boardwalks' and the jetty's fascia), not a thick band.
    steps = 20
    for side in (-1.0, 1.0):
        points = []
        for i in range(steps + 1):
            t = -0.93 + 1.86 * i / steps
            points.append((side * (half_beam(t) + LAP + 0.012), sheer_y(t) - 0.085, t * LENGTH / 2))
        for a, b in zip(points, points[1:]):
            kit.beam("Boat", a, b, 0.028, 0.038, POST, up=(0, 1, 0))
    # Stems: the raked bow and stern posts.
    for sign in (-1, 1):
        z_end = sign * LENGTH / 2
        kit.beam("Boat", (0, keel_y(sign) - 0.02, z_end * 0.975), (0, sheer_y(sign) + 0.26, z_end * 1.04), 0.07, 0.09,
                 HULL, up=(0, 0, 1), bevel=0.01)
    # Canvas cover over a ridge pole between two crutches.
    z_a, z_b = -1.85, 2.0
    ridge = 1.02
    for z in (z_a - 0.25, z_b + 0.2):
        t = z / (LENGTH / 2)
        kit.post("Boat", (0, sheer_y(t) - 0.05, z), (0, ridge + 0.06, z), 0.03, HULL, sides=8)
    kit.post("Boat", (0, ridge + 0.05, z_a - 0.32), (0, ridge + 0.05, z_b + 0.28), 0.032, HULL, sides=8)
    part = kit.part("Canvas")
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    rows = []
    steps = 12
    for i in range(steps + 1):
        z = z_a + (z_b - z_a) * i / steps
        t = z / (LENGTH / 2)
        b, s = half_beam(t) + 0.03, sheer_y(t) + 0.02
        wrinkle = 0.015 * math.sin(i * 1.7)
        pts = [(-b, s - 0.05), (-b * 0.97, s + 0.02), (-b * 0.5, (s + ridge) / 2 - 0.045 + wrinkle), (0.0, ridge),
               (b * 0.5, (s + ridge) / 2 - 0.045 - wrinkle), (b * 0.97, s + 0.02), (b, s - 0.05)]
        rows.append([bm.verts.new((x, y, z)) for x, y in pts])
    slot = part.slot(CANVAS)
    for r0, r1 in zip(rows, rows[1:]):
        for i in range(len(r0) - 1):
            face = bm.faces.new((r0[i], r1[i], r1[i + 1], r0[i + 1]))
            face.material_index = slot
            face.smooth = True
    for row, flip in ((rows[0], False), (rows[-1], True)):
        face = bm.faces.new(tuple(reversed(row)) if flip else tuple(row))
        face.material_index = slot
    tile = kit.specs[CANVAS]["tile"]
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            loop[uv].uv = (co.z / tile, (co.y + abs(co.x)) / tile)
    kit._merge(part, bm, uv)
    kit.collide((-BEAM, -0.3, -LENGTH / 2), (BEAM, 0.5, LENGTH / 2))
    kit.marker("Marker_Bow", (0, sheer_y(-1), -LENGTH / 2), 0.0)


MODELS = {
    "jetty": {"build": jetty, "sheet": {"offset": (6.0, 0.0, -12.0)}},
    "boat": {"build": boat, "sheet": {"offset": (8.65, -0.8, -18.0)}},
}
