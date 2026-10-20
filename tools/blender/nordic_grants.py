"""Grant architecture that is not a building (ART_DIRECTION, the charter shown as architecture).

radio_mast  `user.notify`: a slim galvanised lattice mast, 12 m, on a concrete footing by Genesis's cliff house,
            with a small red beacon at the top (the node `MastLight`, emissive) and a short whip antenna.
formwork    a Genesis draft waiting for approval: on bare rock, an 8 x 6 m rectangle of poured footings with
            timber wall forms on them (boards, soldiers, walers and kickers to stakes), rebar standing out of the
            forms and in cages at the corners, a stack of boards, and a site lamp on a tripod (its head the
            node `SiteLamp`, a cool work light, never amber: amber is kept for `ask`).
Both stand on y = 0 with their origin at the centre of the footprint.
"""
from __future__ import annotations

import math

from nordic_kit import Kit, v3

CONCRETE = "nordic_concrete"
STEEL = "nordic_steel"
BLACK = "nordic_steel_black"
FORM = "nordic_formwork"
REBAR = "nordic_rebar"

MAST_H = 12.0


def radio_mast(kit: Kit):
    m = "Mast"
    kit.box(m, (-0.7, -0.6, -0.7), (0.7, 0.2, 0.7), CONCRETE, bevel=0.03)
    base, top, y0 = 0.56, 0.22, 0.2

    def corner(i, y):
        r = base + (top - base) * (y - y0) / (MAST_H - y0)
        angle = math.radians(90 + 120 * i)
        return v3(r * math.cos(angle), y, -r * math.sin(angle))

    for i in range(3):
        kit.post(m, corner(i, y0), corner(i, MAST_H), 0.034, STEEL, sides=8)
        c = corner(i, y0)
        kit.box(m, (c.x - 0.12, y0, c.z - 0.12), (c.x + 0.12, y0 + 0.025, c.z + 0.12), STEEL, bevel=0.005, segments=1)
    levels = 16
    for j in range(levels + 1):
        y = y0 + 0.25 + (MAST_H - y0 - 0.25) * j / levels
        for i in range(3):
            kit.post(m, corner(i, y), corner((i + 1) % 3, y), 0.011, STEEL, sides=6, smooth=False)
            if j < levels:
                y1 = y0 + 0.25 + (MAST_H - y0 - 0.25) * (j + 1) / levels
                a, b = (corner(i, y), corner((i + 1) % 3, y1)) if j % 2 == 0 else (corner((i + 1) % 3, y), corner(i, y1))
                kit.post(m, a, b, 0.009, STEEL, sides=6, smooth=False)
    # Head: a short tube, the beacon, its cap, and a whip; two dipole arms below.
    kit.post(m, (0, MAST_H - 0.1, 0), (0, MAST_H + 0.25, 0), 0.06, STEEL, sides=10)
    kit.post("MastLight", (0, MAST_H + 0.25, 0), (0, MAST_H + 0.43, 0), 0.075, "nordic_light_red", sides=12)
    kit.post(m, (0, MAST_H + 0.43, 0), (0, MAST_H + 0.47, 0), 0.085, BLACK, sides=12)
    kit.post(m, (0, MAST_H + 0.47, 0), (0, MAST_H + 1.6, 0), 0.012, BLACK, sides=6)
    for y, angle in ((MAST_H - 1.1, 20.0), (MAST_H - 1.9, 140.0)):
        d = v3(math.cos(math.radians(angle)), 0, math.sin(math.radians(angle)))
        kit.post(m, v3(0, y, 0) - d * 0.65, v3(0, y, 0) + d * 0.65, 0.012, STEEL, sides=6)
    kit.collide((-0.7, -0.6, -0.7), (0.7, 0.2, 0.7))
    kit.collide((-0.5, 0.2, -0.5), (0.5, MAST_H, 0.5))
    kit.marker("Marker_Light", (0, MAST_H + 0.34, 0), 0.0)


# ---- the formwork ------------------------------------------------------------------------------------------

HALF_X, HALF_Z = 4.0, 3.0
WALL = 0.25            # the wall to be poured
FORM_TOP = 1.32
FOOTING_TOP = 0.12
DOOR = (-0.6, 0.6)     # a gap left in the front wall


def runs():
    """The wall centre lines: (axis along, fixed coordinate, from, to, outward sign)."""
    cx, cz = HALF_X - 0.25, HALF_Z - 0.25
    return [("x", -cz, -cx, cx, -1), ("x", cz, -cx, cx, 1), ("z", -cx, -cz, cz, -1), ("z", cx, -cz, cz, 1)]


def along_box(kit, part, axis, fixed, a, b, across0, across1, y0, y1, material, wall_run="h", bevel=0.004):
    if axis == "x":
        kit.box(part, (a, y0, fixed + across0), (b, y1, fixed + across1), material, bevel=bevel, segments=1,
                wall_run=wall_run, floor_run="x")
    else:
        kit.box(part, (fixed + across0, y0, a), (fixed + across1, y1, b), material, bevel=bevel, segments=1,
                wall_run=wall_run, floor_run="z")


def formwork(kit: Kit):
    f = "Formwork"
    r = "Rebar"
    half = WALL / 2
    for axis, fixed, a, b, sign in runs():
        # The poured footing, wider than the wall (the long runs take the corners).
        a0, b0 = (a - 0.25, b + 0.25) if axis == "x" else (a + 0.25, b - 0.25)
        along_box(kit, f, axis, fixed, a0, b0, -0.25, 0.25, -0.2, FOOTING_TOP, CONCRETE, bevel=0.015)
        spans = [(a - half, b + half)]
        if axis == "x" and sign < 0:
            spans = [(a - half, DOOR[0]), (DOOR[1], b + half)]
        for s0, s1 in spans:
            for face in (-1, 1):
                # Board faces either side of the wall, soldiers and walers outside each.
                off0, off1 = (half, half + 0.03) if face > 0 else (-half - 0.03, -half)
                along_box(kit, f, axis, fixed, s0, s1, off0, off1, FOOTING_TOP, FORM_TOP, FORM)
                count = max(1, int((s1 - s0) / 0.6))
                for k in range(count + 1):
                    u = s0 + 0.04 + (s1 - s0 - 0.08) * k / count
                    o0, o1 = (half + 0.03, half + 0.13) if face > 0 else (-half - 0.13, -half - 0.03)
                    along_box(kit, f, axis, fixed, u - 0.025, u + 0.025, o0, o1, FOOTING_TOP, FORM_TOP + 0.08, FORM, "v")
                for y in (0.42, 1.02):
                    o0, o1 = (half + 0.13, half + 0.18) if face > 0 else (-half - 0.18, -half - 0.13)
                    along_box(kit, f, axis, fixed, s0 - 0.05, s1 + 0.05, o0, o1, y, y + 0.1, FORM)
            # Kickers from the outer soldiers down to stakes in the rock.
            out = sign
            count = max(1, int((s1 - s0) / 1.8))
            for k in range(count + 1):
                u = s0 + 0.3 + (s1 - s0 - 0.6) * k / max(1, count)
                top = (u, 1.12, fixed + out * (half + 0.16)) if axis == "x" else (fixed + out * (half + 0.16), 1.12, u)
                foot = (u, 0.0, fixed + out * 1.25) if axis == "x" else (fixed + out * 1.25, 0.0, u)
                kit.beam(f, top, foot, 0.05, 0.1, FORM, up=(0, 1, 0))
                kit.box(f, (foot[0] - 0.03, -0.1, foot[2] - 0.03), (foot[0] + 0.03, 0.22, foot[2] + 0.03), FORM,
                        bevel=0.004, segments=1, wall_run="v")
        # Rebar standing out of the forms: verticals along the centre line, two horizontals near the top.
        rebar_spans = [(a - half + 0.08, b + half - 0.08)]
        if axis == "x" and sign < 0:
            rebar_spans = [(a - half + 0.08, DOOR[0] - 0.08), (DOOR[1] + 0.08, b + half - 0.08)]
        for s0, s1 in rebar_spans:
            count = max(1, int((s1 - s0) / 0.25))
            for k in range(count + 1):
                u = s0 + (s1 - s0) * k / count
                for off in (-0.06, 0.06):
                    p0 = (u, FOOTING_TOP, fixed + off) if axis == "x" else (fixed + off, FOOTING_TOP, u)
                    p1 = (u, FORM_TOP + 0.55, fixed + off) if axis == "x" else (fixed + off, FORM_TOP + 0.55, u)
                    kit.post(r, p0, p1, 0.008, REBAR, sides=5, caps=False, smooth=False)
            for y in (FORM_TOP + 0.2, FORM_TOP + 0.45):
                for off in (-0.075, 0.075):
                    p0 = (s0, y, fixed + off) if axis == "x" else (fixed + off, y, s0)
                    p1 = (s1, y, fixed + off) if axis == "x" else (fixed + off, y, s1)
                    kit.post(r, p0, p1, 0.007, REBAR, sides=5, caps=False, smooth=False)
    # Column cages at the corners, taller: where the pavilion's frame will rise.
    cx, cz = HALF_X - 0.25, HALF_Z - 0.25
    for x in (-cx, cx):
        for z in (-cz, cz):
            for dx in (-0.09, 0.09):
                for dz in (-0.09, 0.09):
                    kit.post(r, (x + dx, FOOTING_TOP, z + dz), (x + dx, 3.0, z + dz), 0.009, REBAR, sides=5,
                             caps=False, smooth=False)
            for k in range(9):
                y = FORM_TOP + 0.1 + 0.18 * k
                pts = [(x - 0.1, y, z - 0.1), (x + 0.1, y, z - 0.1), (x + 0.1, y, z + 0.1), (x - 0.1, y, z + 0.1)]
                for p0, p1 in zip(pts, pts[1:] + pts[:1]):
                    kit.post(r, p0, p1, 0.005, REBAR, sides=4, caps=False, smooth=False)
    # A stack of boards on two bearers, outside the back wall.
    for z in (3.75, 4.85):
        kit.box(f, (-2.6, 0.0, z - 0.05), (0.6, 0.1, z + 0.05), FORM, bevel=0.004, segments=1)
    for layer in range(3):
        for k in range(5):
            x0 = -2.4
            z0 = 3.55 + k * 0.29 + (0.06 if layer % 2 else 0.0)
            kit.box(f, (x0 - 0.3 * (layer % 2), 0.1 + 0.03 * layer, z0), (x0 + 3.0 - 0.3 * (layer % 2), 0.13 + 0.03 * layer,
                    z0 + 0.22), FORM, bevel=0.003, segments=1, floor_run="x")
    site_lamp(kit, v3(HALF_X + 1.3, 0.0, -HALF_Z - 1.2))
    # Colliders: the footings and the forms (the gap in the front stays open).
    for axis, fixed, a, b, sign in runs():
        spans = [(a - half - 0.12, b + half + 0.12)]
        if axis == "x" and sign < 0:
            spans = [(a - half - 0.12, DOOR[0]), (DOOR[1], b + half + 0.12)]
        for s0, s1 in spans:
            if axis == "x":
                kit.collide((s0, -0.2, fixed - 0.3), (s1, FORM_TOP + 0.1, fixed + 0.3))
            else:
                kit.collide((fixed - 0.3, -0.2, s0), (fixed + 0.3, FORM_TOP + 0.1, s1))


def site_lamp(kit: Kit, at):
    """A work light on a tripod, aimed in over the formwork."""
    s = "SiteStand"
    hub = at + v3(0, 1.1, 0)
    for k in range(3):
        angle = math.radians(30 + 120 * k)
        foot = at + v3(0.55 * math.cos(angle), 0.0, 0.55 * math.sin(angle))
        kit.post(s, foot, hub, 0.016, BLACK, sides=6)
    kit.post(s, hub - v3(0, 0.05, 0), hub + v3(0, 1.6, 0), 0.022, BLACK, sides=8)
    head = hub + v3(0, 1.68, 0)
    aim = (v3(0, 0.5, 0) - head)
    yaw = math.atan2(-aim.x, -aim.z)
    # The head: a dark housing with its lens (the node SiteLamp) facing the formwork.
    from mathutils import Matrix
    turn = Matrix.Translation(head) @ Matrix.Rotation(yaw, 4, "Y") @ Matrix.Rotation(math.radians(-25), 4, "X")
    kit.box(s, (-0.2, -0.14, -0.04), (0.2, 0.14, 0.1), BLACK, bevel=0.012, segments=1, matrix=turn)
    kit.box("SiteLamp", (-0.17, -0.11, -0.05), (0.17, 0.11, -0.035), "nordic_light_cool", bevel=0.0, matrix=turn)
    kit.marker("Marker_Lamp", head, yaw)
    kit.collide((at.x - 0.4, 0.0, at.z - 0.4), (at.x + 0.4, 2.0, at.z + 0.4))


MODELS = {
    "radio_mast": {"build": radio_mast, "sheet": {"offset": (15.0, 0.0, 11.0)}},
    "formwork": {"build": formwork, "sheet": {"offset": (4.0, 0.0, 12.0)}},
}
