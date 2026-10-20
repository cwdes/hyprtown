"""The council hall: the owner's council's own building, on its own islet south of the draft boardwalk (DECISIONS 191).

Outside it is one of the family: a long low box of board-formed concrete and glass under a flat timber roof that
oversails it, black timber on its blind west end. Inside it is a rotunda in a box, after the Nordic Classicism of
Asplund's Stockholm library and Lewerentz: a round chamber in the middle (a concrete drum, 10.8 m across inside)
around the round table, its twelve fluted concrete columns carrying a ring entablature with a bronze inscription in
Greek (Pericles in Thucydides 2.40: "we love beauty with thrift and wisdom without softness"), over which a lantern
rises through the roof: a clerestory of glass all round and an oculus over the table. Between the columns and the drum
two tiers of stone benches with oak seats run round the chamber, where the owner or visitors sit and watch. In the drum's
back, on the axis of the door, a niche for a marble bust. The stoa (-Z) faces north over the water up the boardwalk:
eight fluted columns under the roof's oversail, a wider bay in the middle where the steps come down to the boardwalk.

The wings either side of the drum are rooms of their own, reached through openings in the drum: west the reading room
(its glass to the stoa, its blind end wall for shelves, a tall window at its back end for a desk), east the alcoves for
side conversations (glass to the stoa and to the open sea east). Behind the drum (DECISIONS 195: the owner found the
back wall cut off by the chamber) the box runs on 7.5 m deeper: a gallery round the drum's back where the members
live, a row of studies open to it with a hearth in a chimney breast on the door's axis, the drum's curved outer wall
its inner side. Furnished at runtime (scripts/nordic/interiors/council_hall.gd): the round table and its seven
chairs, the speaker's place, the reading table and lectern, the alcoves' seats, the bust, the lamps, the studies.

Coordinates (Godot's, the kit's): origin at the chamber's middle on its floor, -Z out to the stoa. Polar angles theta
in degrees from -Z toward +X (0 the door, 90 the east wing, 180 the niche, 270 the west wing).
Levels: floor 0, the ceiling and the entablature's top 4.15, roof top 4.6, the lantern's roof 7.2 to 7.55; the stoa at
-0.03, its steps landing at -0.68 (4 risers).
"""
from __future__ import annotations

import math
from pathlib import Path

import bpy
from mathutils import Vector

from nordic_kit import Kit, v3

CONCRETE = "nordic_concrete"
FLOOR = "nordic_concrete_floor"
TIMBER = "nordic_timber_black"
DECK = "nordic_deck"
OAK = "nordic_oak"
ROOF = "nordic_roof"
STEEL = "nordic_steel_black"
BRONZE = "nordic_bronze"
GLASS = "nordic_glass"

FONT = Path(__file__).resolve().parents[2] / "assets/fonts/eb_garamond/EBGaramond-Variable.ttf"
INSCRIPTION = "ΦΙΛΟΚΑΛΟΥΜΕΝ ΤΕ ΓΑΡ ΜΕΤ ΕΥΤΕΛΕΙΑΣ ΚΑΙ ΦΙΛΟΣΟΦΟΥΜΕΝ ΑΝΕΥ ΜΑΛΑΚΙΑΣ"

FOOT = -1.2
CEIL = 4.15
ROOF_TOP = 4.6
# The drum: the chamber's wall, from the floor to the ceiling.
R_IN, R_OUT = 5.4, 5.75
# The box round it: the wings' end planes (the east glass, the west wall's inside face), the front glass's plane
# (the drum touches it at the door) and the back wall's inside face, 7.5 m behind the drum's back.
X_END = 13.0
Z_FRONT = -5.75
Z_BACK = 13.25
WALL = 0.35
# The openings through the drum: (theta, half width, height).
DOOR = (0.0, 0.9, 3.0)
EAST = (90.0, 1.1, 3.0)
WEST = (270.0, 1.1, 3.0)
# The niche in the drum's back, on the door's axis: half width, sill, head, depth.
NICHE = (0.55, 1.05, 2.6, 0.28)
# The chamber's columns and their entablature.
R_COL = 4.15
COLUMNS = 12
ENT0 = 3.35
ENT_IN, ENT_OUT = 3.93, 4.45
# The lantern over the table: its wall, the clerestory's sill and head, its roof and the oculus.
LANT_IN, LANT_OUT = 3.95, 4.35
CLER0, CLER1 = 4.75, 6.15
LANT_TOP = 7.2
LANT_ROOF = 7.55
OCULUS = 0.85
PIERS = 16
# The benches: two tiers round the chamber between the openings, (inner radius, outer radius, seat top).
TIERS = ((4.6, 5.0, 0.42), (5.0, R_IN, 0.84))
BENCH_ARCS = ((17.0, 73.0), (107.0, 166.0), (194.0, 253.0), (287.0, 343.0))
SEAT = 0.04  # the oak seat's thickness
# The stoa: its floor's front edge, its columns' line and their x (the middle bay wider for the steps).
STOA_Y = -0.03
STOA_Z0 = -9.65
STOA_COL_Z = -9.25
STOA_COLS_X = (-12.1, -9.5, -6.9, -4.3, -1.7, 1.7, 4.3, 6.9, 9.5, 12.1)
STEPS_X = (-1.4, 1.4)
STEP_FOOT_Y = -0.68
# The roof slab's extent (it oversails the stoa, the glass and the ends).
ROOF_X = 13.45
ROOF_Z0, ROOF_Z1 = -10.1, 13.85
# The window in the blind west wall at the reading room's back end (a writing desk under it): z0, z1, sill, head.
WINDOW_WEST = (3.2, 4.4, 0.85, 3.0)
# The hearth on the door's axis in the back wall: the chimney breast's half width and depth into the room, its
# firebox mouth (x0, x1, y0, y1) and the firebox's depth back into the breast.
HEARTH_HALF, HEARTH_DEPTH = 1.2, 0.55
HEARTH_BOX = (-0.7, 0.7, 0.4, 1.1)
HEARTH_BACK = 0.45
# The glazing.
TRANSOM = 3.0
# The lamps: the chamber, the reading room, the alcove, the exedra; then the gallery's studies west to east (the
# hearth's lounge on the axis) and the desk under the west window (scripts/nordic/interiors/council_hall.gd STUDIES).
LAMPS = {"Lamp_1": (0.0, 3.1, 0.0), "Lamp_2": (-9.2, 2.5, -3.9), "Lamp_3": (9.4, 2.5, -3.7), "Lamp_4": (9.6, 3.7, 3.9),
         "Lamp_5": (-11.15, 2.5, 9.6), "Lamp_6": (-7.5, 2.5, 9.6), "Lamp_7": (-3.85, 2.5, 9.6), "Lamp_8": (0.0, 2.6, 9.0),
         "Lamp_9": (3.85, 2.5, 9.6), "Lamp_10": (7.5, 2.5, 9.6), "Lamp_11": (11.15, 2.5, 9.6), "Lamp_12": (-12.0, 2.3, 3.8)}


# ---- polar helpers ------------------------------------------------------------------------------------------------

def polar(r: float, theta: float, y: float) -> Vector:
    t = math.radians(theta)
    return v3(r * math.sin(t), y, -r * math.cos(t))


def _uv(kit: Kit, material: str, along: float, across: float) -> tuple[float, float]:
    spec = kit.specs.get(material, {})
    tile = spec.get("tile") or 1.0
    u, v = along / tile, across / tile
    return (v, u) if spec.get("grain") == "v" else (u, v)


def arc(kit: Kit, part, r0, r1, y0, y1, a0, a1, material, sides=None, faces=("in", "out", "top", "bottom", "ends"),
        step=4.0):
    """An annular sector from radius r0 to r1, y0 to y1, theta a0 to a1 (degrees): its curved faces shaded smooth,
    its level and end faces flat, each group with its own vertices so nothing smooths round a corner. UVs at real
    scale: board-formed concrete's boards run level round it, its tops' grain along x. `sides` overrides the material
    by group ("in", "out", "top", "bottom", "ends")."""
    part = kit.part(part)
    sides = sides or {}
    tmp, tmp_uv = kit._scratch()
    n = max(1, int(math.ceil(abs(a1 - a0) / step)))
    angles = [a0 + (a1 - a0) * k / n for k in range(n + 1)]

    def finish(face, group, expected, uv_of):
        mat = sides.get(group) or material
        face.normal_update()
        if face.normal.dot(expected) < 0:
            face.normal_flip()
        face.material_index = part.slot(mat)
        for loop in face.loops:
            loop[tmp_uv].uv = uv_of(loop.vert, mat)

    def strip(radius, outward, group):
        lower = [tmp.verts.new(polar(radius, a, y0)) for a in angles]
        upper = [tmp.verts.new(polar(radius, a, y1)) for a in angles]
        around = {}
        for k, a in enumerate(angles):
            around[lower[k]] = around[upper[k]] = math.radians(a) * radius
        for k in range(n):
            face = tmp.faces.new((lower[k], lower[k + 1], upper[k + 1], upper[k]))
            mid = math.radians((angles[k] + angles[k + 1]) / 2)
            radial = Vector((math.sin(mid), 0.0, -math.cos(mid))) * (1.0 if outward else -1.0)
            finish(face, group, radial, lambda vert, mat: _uv(kit, mat, around[vert], vert.co.y))
            face.smooth = True

    def level(y, up, group):
        expected = Vector((0.0, 1.0 if up else -1.0, 0.0))
        uv_of = lambda vert, mat: _uv(kit, mat, vert.co.x, vert.co.z)
        outer = [tmp.verts.new(polar(r1, a, y)) for a in angles]
        if r0 <= 1e-4:
            centre = tmp.verts.new(v3(0.0, y, 0.0))
            for k in range(n):
                finish(tmp.faces.new((centre, outer[k], outer[k + 1])), group, expected, uv_of)
            return
        inner = [tmp.verts.new(polar(r0, a, y)) for a in angles]
        for k in range(n):
            face = tmp.faces.new((inner[k], outer[k], outer[k + 1], inner[k + 1]))
            finish(face, group, expected, uv_of)
            face.smooth = False

    def end(a, sign):
        quad = [tmp.verts.new(polar(r0, a, y0)), tmp.verts.new(polar(r1, a, y0)),
                tmp.verts.new(polar(r1, a, y1)), tmp.verts.new(polar(r0, a, y1))]
        t = math.radians(a)
        tangent = Vector((math.cos(t), 0.0, math.sin(t))) * sign
        face = tmp.faces.new(quad)
        finish(face, "ends", tangent, lambda vert, mat: _uv(kit, mat, math.hypot(vert.co.x, vert.co.z), vert.co.y))
        face.smooth = False

    if "in" in faces and r0 > 1e-4:
        strip(r0, False, "in")
    if "out" in faces:
        strip(r1, True, "out")
    if "top" in faces:
        level(y1, True, "top")
    if "bottom" in faces:
        level(y0, False, "bottom")
    if "ends" in faces and abs(a1 - a0) < 359.9:
        end(a0, -1.0)
        end(a1, 1.0)
    kit._merge(part, tmp, tmp_uv)


def arc_collider(kit: Kit, r0, r1, y0, y1, a0, a1, step=7.5):
    """The colliders of an annular sector: a beam per step of the arc, along its chord at the middle radius."""
    n = max(1, int(math.ceil(abs(a1 - a0) / step)))
    mid = (r0 + r1) / 2
    for k in range(n):
        ta, tb = a0 + (a1 - a0) * k / n, a0 + (a1 - a0) * (k + 1) / n
        # Each chord a hair longer than the arc's, so the pieces overlap and nothing slips between them.
        pa, pb = polar(mid, ta - 0.4, (y0 + y1) / 2), polar(mid, tb + 0.4, (y0 + y1) / 2)
        kit.collide_beam(pa, pb, r1 - r0, y1 - y0)


def ring_wall(kit: Kit, part, r0, r1, y0, y1, gaps, material, sides=None, collide=True):
    """A full ring with gaps [(theta, half angle)], the arcs between them."""
    cuts = sorted(gaps)
    for k, (theta, half) in enumerate(cuts):
        nxt, nhalf = cuts[(k + 1) % len(cuts)]
        a0, a1 = theta + half, nxt - nhalf
        if a1 <= a0:
            a1 += 360.0
        arc(kit, part, r0, r1, y0, y1, a0, a1, material, sides=sides)
        if collide:
            arc_collider(kit, r0, r1, y0, y1, a0, a1)


def half_angle(half_width: float, radius: float) -> float:
    return math.degrees(math.asin(half_width / radius))


def fluted_column(kit: Kit, part, base: Vector, height: float, r0: float, r1: float, material, flutes=20, depth=0.018,
                  rings=2, entasis=0.012):
    """A Doric shaft: `flutes` shallow flutes meeting at sharp arrises, tapering from r0 to r1 with a slight swell
    (entasis), shaded smooth in each flute. UVs: around, and up the shaft (the boards of a stave form run up it)."""
    part = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    per = 3  # vertices per flute: the arris and two across the flute's hollow
    count = flutes * per
    slot = part.slot(material)
    levels = [height * k / rings for k in range(rings + 1)]
    grid = []
    for y in levels:
        t = y / height
        radius = r0 + (r1 - r0) * t + entasis * math.sin(math.pi * t)
        row = []
        for k in range(count):
            phi = 2 * math.pi * k / count
            frac = (k % per) / per
            r = radius - depth * math.sin(math.pi * frac)
            row.append(tmp.verts.new(base + v3(r * math.cos(phi), y, r * math.sin(phi))))
        grid.append(row)
    for j in range(rings):
        for k in range(count):
            q = (k + 1) % count
            # Each flute its own smooth group: the arris vertex is shared, so the hollow shades round, the arris stays sharp
            # enough at this depth.
            face = tmp.faces.new((grid[j][k], grid[j + 1][k], grid[j + 1][q], grid[j][q]))
            face.normal_update()
            mid = (grid[j][k].co + grid[j][q].co) / 2 - base
            if face.normal.dot(Vector((mid.x, 0.0, mid.z))) < 0:
                face.normal_flip()
            face.material_index = slot
            face.smooth = True
            for loop in face.loops:
                co = loop.vert.co - base
                around = math.atan2(co.z, co.x)
                if k == count - 1 and loop.vert in (grid[j][q], grid[j + 1][q]):
                    around += 2 * math.pi
                if around < 0:
                    around += 2 * math.pi
                loop[tmp_uv].uv = _uv(kit, material, co.y, around * r0)
    kit._merge(part, tmp, tmp_uv)


def capital(kit: Kit, part, top: Vector, r: float, material):
    """A Doric capital pared down: an echinus flaring from the shaft to the abacus, and the square abacus."""
    echinus = 0.13
    abacus = 0.1
    side = r * 2.7
    # The echinus as a short frustum of 24 sides.
    part_ = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    sides = 24
    slot = part_.slot(material)
    low = [tmp.verts.new(top + v3(r * math.cos(2 * math.pi * k / sides), -echinus - abacus, r * math.sin(2 * math.pi * k / sides)))
           for k in range(sides)]
    high = [tmp.verts.new(top + v3(side * 0.47 * math.cos(2 * math.pi * k / sides), -abacus, side * 0.47 * math.sin(2 * math.pi * k / sides)))
            for k in range(sides)]
    for k in range(sides):
        j = (k + 1) % sides
        face = tmp.faces.new((low[k], high[k], high[j], low[j]))
        face.normal_update()
        mid = (low[k].co + low[j].co) / 2 - top
        if face.normal.dot(Vector((mid.x, 0.0, mid.z))) < 0:
            face.normal_flip()
        face.material_index = slot
        face.smooth = True
        for loop in face.loops:
            co = loop.vert.co - top
            loop[tmp_uv].uv = _uv(kit, material, math.atan2(co.z, co.x) * r, co.y)
    kit._merge(part_, tmp, tmp_uv)
    kit.box(part, top + v3(-side / 2, -abacus, -side / 2), top + v3(side / 2, 0.0, side / 2), material, bevel=0.012,
            segments=1)


# ---- the inscription ----------------------------------------------------------------------------------------------

def glyph(char: str, size: float, depth: float, cache: dict):
    """One letter as a mesh (x along the line from its left edge, y up from the baseline, z toward the reader, 0..depth;
    depth 0 for a flat letter, its face toward the reader), from EB Garamond (assets/fonts, SIL OFL 1.1): ([(x, y, z)], [face index tuples], its width)."""
    if char in cache:
        return cache[char]
    font = bpy.data.fonts.load(str(FONT), check_existing=True)
    curve = bpy.data.curves.new("Letter", "FONT")
    curve.body = char
    curve.font = font
    curve.size = size
    curve.extrude = depth / 2
    curve.resolution_u = 2
    obj = bpy.data.objects.new("Letter", curve)
    bpy.context.scene.collection.objects.link(obj)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    evaluated = obj.evaluated_get(depsgraph)
    mesh = evaluated.to_mesh()
    verts = [(v.co.x, v.co.y, v.co.z + depth / 2) for v in mesh.vertices]
    faces = [tuple(p.vertices) for p in mesh.polygons]
    evaluated.to_mesh_clear()
    bpy.data.objects.remove(obj)
    bpy.data.curves.remove(curve)
    if verts:
        left = min(v[0] for v in verts)
        verts = [(x - left, y, z) for x, y, z in verts]
        width = max(v[0] for v in verts)
    else:
        width = 0.0
    cache[char] = (verts, faces, width)
    return cache[char]


def inscription(kit: Kit, part, radius: float, y_base: float, size: float, centre: float, span: float):
    """The inscription in bronze letters on the frieze's inner face at `radius`, reading left to right from the
    chamber's middle, centred on theta `centre` and laid evenly over `span` degrees as a carver lays out a ring: each
    letter in its own cell, its middle on the cell's, words parted by a raised point (the inscriptions' interpunct).
    The letters are flat bronze 5 mm proud of the frieze: modelled in relief their sides tripled the triangles."""
    cache: dict = {}
    words = INSCRIPTION.split()
    cells = []
    for w, word in enumerate(words):
        if w:
            cells.append("\u00b7")
        cells.extend(word)
    part = kit.part(part)
    tmp, tmp_uv = kit._scratch()
    slot = part.slot(BRONZE)
    pitch = span / len(cells)
    for index, char in enumerate(cells):
        verts, faces, width = glyph(char, size, 0.0, cache)
        if not verts:
            continue
        middle = centre - span / 2 + pitch * (index + 0.5)
        made = []
        for x, y, z in verts:
            theta = middle + math.degrees((x - width / 2) / radius)
            made.append(tmp.verts.new(polar(radius - 0.005 - z, theta, y_base + y)))
        for face in faces:
            try:
                new = tmp.faces.new([made[i] for i in face])
            except ValueError:
                continue
            new.material_index = slot
            new.smooth = False
    for face in tmp.faces:
        for loop in face.loops:
            loop[tmp_uv].uv = (loop.vert.co.x, loop.vert.co.y)
    kit._merge(part, tmp, tmp_uv)


# ---- the building -------------------------------------------------------------------------------------------------

def council_hall(kit: Kit):
    s = "Shell"
    door_half = half_angle(DOOR[1], R_IN)
    side_half = half_angle(EAST[1], R_IN)

    # The floor: one slab under the chamber and both wings, down into the rock: oak in the wings, and in the chamber
    # a disc of honed concrete laid on it.
    kit.box(s, (-X_END - WALL, -0.35, Z_FRONT - 0.1), (X_END + 0.12, 0.0, Z_BACK + WALL), CONCRETE,
            sides={"top": OAK}, bevel=0.0, floor_run="x")
    arc(kit, s, 0.0, R_IN + 0.05, 0.0, 0.004, 0.0, 360.0, FLOOR, faces=("top",))
    kit.box(s, (-X_END - WALL, FOOT, Z_FRONT), (X_END + 0.1, -0.35, Z_BACK + WALL - 0.1), CONCRETE, bevel=0.0)
    kit.collide((-X_END - WALL, -0.35, Z_FRONT - 0.1), (X_END + 0.12, 0.0, Z_BACK + WALL))
    # An inlaid ring of bronze round the table's place, and a marble disc where the speaker stands (the bema).
    arc(kit, s, 2.85, 2.9, 0.0, 0.007, 0.0, 360.0, BRONZE, faces=("top",))

    # The drum, from the floor to the ceiling: its openings to the stoa and the wings, lintels over them.
    ring_wall(kit, s, R_IN, R_OUT, 0.0, CEIL, [(DOOR[0], door_half), (EAST[0], side_half), (WEST[0], side_half),
                                                (180.0, half_angle(NICHE[0], R_IN))], CONCRETE)
    for theta, half, head in ((DOOR[0], door_half, DOOR[2]), (EAST[0], side_half, EAST[2]), (WEST[0], side_half, WEST[2])):
        arc(kit, s, R_IN, R_OUT, head, CEIL, theta - half, theta + half, CONCRETE)
        arc_collider(kit, R_IN, R_OUT, head, CEIL, theta - half, theta + half)
    # The niche: the drum's full thickness below its sill and over its head, thinner between (its back the drum's
    # outer skin), a bronze sill plate.
    niche_half = half_angle(NICHE[0], R_IN)
    arc(kit, s, R_IN, R_OUT, 0.0, NICHE[1], 180.0 - niche_half, 180.0 + niche_half, CONCRETE)
    arc(kit, s, R_IN, R_OUT, NICHE[2], CEIL, 180.0 - niche_half, 180.0 + niche_half, CONCRETE)
    arc(kit, s, R_IN + NICHE[3], R_OUT, NICHE[1], NICHE[2], 180.0 - niche_half, 180.0 + niche_half, CONCRETE)
    arc_collider(kit, R_IN, R_OUT, 0.0, CEIL, 180.0 - niche_half, 180.0 + niche_half)
    # The door's bronze frame, its jambs and head in the drum's thickness.
    for sign in (-1.0, 1.0):
        a = DOOR[0] + sign * door_half
        inner, outer = polar(R_IN - 0.01, a, 0.0), polar(R_OUT + 0.01, a, 0.0)
        kit.beam(s, inner + v3(0, 0, 0), inner + v3(0, DOOR[2], 0), 0.07, 0.05, BRONZE, up=(outer - inner))
        kit.beam(s, outer, outer + v3(0, DOOR[2], 0), 0.07, 0.05, BRONZE, up=(outer - inner))

    # The chamber's columns and their entablature: an architrave, a frieze (the inscription on its inner face), a
    # projecting cornice under the ceiling.
    for k in range(COLUMNS):
        theta = 15.0 + 30.0 * k
        base = polar(R_COL, theta, 0.0)
        fluted_column(kit, s, base, ENT0 - 0.23, 0.215, 0.18, CONCRETE)
        capital(kit, s, base + v3(0, ENT0, 0), 0.18, CONCRETE)
        kit.collide(base + v3(-0.2, 0.0, -0.2), base + v3(0.2, ENT0, 0.2))
    arc(kit, s, ENT_IN, ENT_OUT, ENT0, ENT0 + 0.3, 0.0, 360.0, CONCRETE)
    arc(kit, s, ENT_IN - 0.03, ENT_IN + 0.02, ENT0 + 0.3, ENT0 + 0.34, 0.0, 360.0, CONCRETE, faces=("in", "top", "bottom"))
    arc(kit, s, ENT_IN + 0.02, ENT_OUT, ENT0 + 0.3, CEIL - 0.13, 0.0, 360.0, CONCRETE, faces=("in", "out"))
    arc(kit, s, ENT_IN - 0.08, ENT_OUT, CEIL - 0.13, CEIL, 0.0, 360.0, CONCRETE, faces=("in", "bottom", "out"))
    inscription(kit, "Inscription", ENT_IN + 0.02, ENT0 + 0.41, 0.26, 0.0, 320.0)

    # The lantern: its wall from the entablature through the roof, the clerestory all round (piers between panes),
    # its roof oversailing with the oculus over the table, glazed.
    arc(kit, s, LANT_IN, LANT_OUT, CEIL, CLER0, 0.0, 360.0, CONCRETE, faces=("in", "out", "top"))
    arc(kit, s, LANT_IN, LANT_OUT, CLER1, LANT_TOP, 0.0, 360.0, CONCRETE, faces=("in", "out", "bottom"))
    pier = 4.5
    for k in range(PIERS):
        theta = 360.0 * k / PIERS
        arc(kit, s, LANT_IN, LANT_OUT, CLER0, CLER1, theta - pier / 2, theta + pier / 2, CONCRETE,
            faces=("in", "out", "ends"))
        a, b = theta + pier / 2, theta + 360.0 / PIERS - pier / 2
        mid_r = (LANT_IN + LANT_OUT) / 2
        kit.quad("Glass", [polar(mid_r, a, CLER0), polar(mid_r, b, CLER0), polar(mid_r, b, CLER1), polar(mid_r, a, CLER1)],
                 GLASS, uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
    arc(kit, s, OCULUS, LANT_OUT + 0.35, LANT_TOP, LANT_ROOF, 0.0, 360.0, CONCRETE, sides={"top": ROOF})
    arc(kit, s, OCULUS, OCULUS + 0.12, LANT_ROOF, LANT_ROOF + 0.18, 0.0, 360.0, CONCRETE)
    arc(kit, s, 0.0, OCULUS + 0.01, LANT_ROOF + 0.17, LANT_ROOF + 0.175, 0.0, 360.0, GLASS, faces=("top", "bottom"))
    # The oculus's bronze ring, its soffit.
    arc(kit, s, OCULUS - 0.01, OCULUS + 0.06, LANT_TOP - 0.03, LANT_TOP, 0.0, 360.0, BRONZE, faces=("in", "bottom"))

    # The benches: two tiers of honed concrete with oak seats, between the openings.
    for a0, a1 in BENCH_ARCS:
        for r0, r1, top in TIERS:
            arc(kit, s, r0, r1, 0.0, top - SEAT, a0, a1, FLOOR, faces=("in", "ends"))
            arc(kit, s, r0 - 0.03, r1, top - SEAT, top, a0, a1, OAK, faces=("in", "top", "bottom", "ends"))
            arc_collider(kit, r0, r1, 0.0, top, a0, a1)

    # The box: the back wall with the hearth's chimney breast on the axis, the blind west end (black timber outside)
    # with one tall window at the reading room's back end, the glass to the stoa and the east.
    kit.box(s, (-X_END - WALL, FOOT, Z_BACK), (X_END + 0.06, CEIL, Z_BACK + WALL), CONCRETE, bevel=0.02)
    kit.ties(s, "z", Z_BACK + WALL, 1, -X_END, X_END, -0.3, CEIL - 0.1)
    kit.ties(s, "z", Z_BACK, -1, -X_END + 0.1, X_END - 0.1, 0.1, CEIL - 0.1,
             avoid=[(-HEARTH_HALF - 0.1, HEARTH_HALF + 0.1, 0.0, CEIL)])
    kit.collide((-X_END - WALL, 0.0, Z_BACK), (X_END + 0.06, CEIL, Z_BACK + WALL))
    hearth(kit)
    wz0, wz1, wy0, wy1 = WINDOW_WEST
    kit.wall(s, "x", -X_END - WALL, -X_END, Z_FRONT - 0.12, Z_BACK, FOOT, CEIL, CONCRETE, openings=[WINDOW_WEST])
    kit.wall(s, "x", -X_END - WALL - 0.035, -X_END - WALL, Z_FRONT - 0.12, Z_BACK + WALL, -0.4, CEIL, TIMBER,
             openings=[WINDOW_WEST], bevel=0.004, wall_run="v")
    kit.battens(s, "x", -X_END - WALL - 0.035, -1, Z_FRONT - 0.12, wz0 - 0.03, -0.4, CEIL)
    kit.battens(s, "x", -X_END - WALL - 0.035, -1, wz1 + 0.03, Z_BACK + WALL, -0.4, CEIL)
    kit.glazing("Glass", "Frames", "x", -X_END - WALL / 2, wz0, wz1, wy0, wy1, frame_d=WALL + 0.02)
    kit.ties(s, "x", -X_END, 1, Z_FRONT + 0.1, Z_BACK - 0.1, 0.1, CEIL - 0.1,
             avoid=[(wz0 - 0.1, wz1 + 0.1, wy0 - 0.1, wy1 + 0.1)])
    kit.collide((-X_END - WALL, 0.0, Z_FRONT - 0.12), (-X_END, CEIL, Z_BACK))
    # The front glass either side of the drum, which bulges between them to the glass's plane at the door.
    glass_from = 1.3
    kit.glazing("Glass", "Frames", "z", Z_FRONT, glass_from, X_END, 0.0, CEIL, mullions=(3.6, 6.0, 8.4, 10.8),
                transoms=(TRANSOM,), frame_d=0.12)
    kit.glazing("Glass", "Frames", "z", Z_FRONT, -X_END, -glass_from, 0.0, CEIL, mullions=(-10.8, -8.4, -6.0, -3.6),
                transoms=(TRANSOM,), frame_d=0.12)
    kit.glazing("Glass", "Frames", "x", X_END, Z_FRONT, Z_BACK, 0.0, CEIL, mullions=(-3.0, -0.2, 2.8, 5.5, 8.2, 10.9),
                transoms=(TRANSOM,), frame_d=0.12)
    for x0, x1 in ((glass_from, X_END), (-X_END, -glass_from)):
        kit.collide((x0, 0.0, Z_FRONT - 0.06), (x1, CEIL, Z_FRONT + 0.06))
    kit.collide((X_END - 0.06, 0.0, Z_FRONT), (X_END + 0.06, CEIL, Z_BACK))
    # Where the glass meets the drum: a concrete pier fills the drum's curve back to it, each side of the door.
    for sign in (-1.0, 1.0):
        x0, x1 = sorted((sign * (DOOR[1] + 0.1), sign * glass_from))
        kit.box(s, (x0, 0.0, Z_FRONT), (x1, CEIL, Z_FRONT + 0.32), CONCRETE, bevel=0.01)

    # The ceiling and roof over the box and the stoa: weathered timber over an oak soffit, round the lantern.
    roof_ring(kit, s, LANT_OUT + 0.01, CEIL, ROOF_TOP)

    # The stoa: honed concrete paving before the glass, eight fluted columns under the roof's oversail, the middle bay
    # wider where the steps go down to the boardwalk.
    d = "Deck"
    kit.box(d, (-X_END - WALL, -0.45, STOA_Z0), (X_END + 0.12, STOA_Y, Z_FRONT - 0.1), CONCRETE, sides={"top": FLOOR},
            bevel=0.012, segments=1, floor_run="x")
    kit.collide((-X_END - WALL, -0.45, STOA_Z0), (X_END + 0.12, STOA_Y, Z_FRONT - 0.1))
    for x in STOA_COLS_X:
        base = v3(x, STOA_Y, STOA_COL_Z)
        fluted_column(kit, s, base, CEIL - STOA_Y - 0.23, 0.22, 0.185, CONCRETE)
        capital(kit, s, base + v3(0, CEIL - STOA_Y, 0), 0.185, CONCRETE)
        kit.collide(base + v3(-0.21, 0.0, -0.21), base + v3(0.21, CEIL - STOA_Y, 0.21))
    foot = kit.steps(d, "z", -1, STEPS_X[0], STEPS_X[1], STOA_Z0, STOA_Y, STEP_FOOT_Y, 4, 0.32, FLOOR)
    kit.marker("Marker_StairFoot", (0.0, STEP_FOOT_Y, foot), 0.0)
    kit.marker("Marker_Entrance", (0.0, 0.0, -R_IN + 0.5), math.pi)

    # Warm lights hang at these (the bake's InteriorLight; the room's own lamps are its interior's).
    for name, at in LAMPS.items():
        kit.marker(name, at, 0.0)


def hearth(kit: Kit):
    """The hearth on the door's axis: a chimney breast of board-formed concrete standing proud of the back wall from
    the floor to the ceiling and on through the roof as a flue, its firebox raised in its face (sooted), a concrete
    hearth bench before it; Marker_Fire in the firebox for the room's fire (as the lodge's)."""
    s = "Shell"
    soot = "nordic_soot"
    z0, z1 = Z_BACK - HEARTH_DEPTH, Z_BACK
    back = z1 - HEARTH_BACK
    x0, x1, y0, y1 = HEARTH_BOX
    kit.wall(s, "z", z0, back, -HEARTH_HALF, HEARTH_HALF, 0.0, CEIL, CONCRETE, openings=[HEARTH_BOX])
    kit.box(s, (-HEARTH_HALF, 0.0, back), (HEARTH_HALF, CEIL, z1 + 0.01), CONCRETE, bevel=0.0)
    kit.ties(s, "z", z0, -1, -HEARTH_HALF + 0.1, HEARTH_HALF - 0.1, 1.4, CEIL - 0.1, du=0.75)
    e = 0.002
    kit.quad(s, ((x1, y0, back - e), (x0, y0, back - e), (x0, y1, back - e), (x1, y1, back - e)), soot)
    kit.quad(s, ((x0 + e, y0, z0), (x0 + e, y0, back), (x0 + e, y1, back), (x0 + e, y1, z0)), soot)
    kit.quad(s, ((x1 - e, y0, back), (x1 - e, y0, z0), (x1 - e, y1, z0), (x1 - e, y1, back)), soot)
    kit.quad(s, ((x0, y1 - e, z0), (x1, y1 - e, z0), (x1, y1 - e, back), (x0, y1 - e, back)), soot)
    kit.quad(s, ((x0, y0 + e, back), (x1, y0 + e, back), (x1, y0 + e, z0), (x0, y0 + e, z0)), soot)
    # The hearth bench: a low concrete shelf the width of the breast before the firebox.
    kit.box(s, (-HEARTH_HALF, 0.0, z0 - 0.5), (HEARTH_HALF, 0.4, z0), CONCRETE, bevel=0.015)
    kit.collide((-HEARTH_HALF, 0.0, z0 - 0.5), (HEARTH_HALF, CEIL, z1))
    # The flue through the roof.
    kit.box(s, (-0.45, ROOF_TOP - 0.05, z1 - 0.95), (0.45, ROOF_TOP + 1.0, z1 - 0.05), CONCRETE, bevel=0.015)
    kit.marker("Marker_Fire", ((x0 + x1) / 2, y0, (z0 + back) / 2), 0.0)


def roof_ring(kit: Kit, part, hole: float, y0: float, y1: float, rays: int = 96):
    """The roof slab over the box and the stoa with the lantern's round hole: top (membrane), soffit (oak), the hole's
    cheek and the slab's edges, as quads between the hole's circle and the slab's rectangle along rays from the
    middle (the rectangle's corners among them)."""
    corners = [(ROOF_X, ROOF_Z0), (ROOF_X, ROOF_Z1), (-ROOF_X, ROOF_Z1), (-ROOF_X, ROOF_Z0)]
    angles = sorted({360.0 * k / rays for k in range(rays)} |
                    {math.degrees(math.atan2(x, -z)) % 360.0 for x, z in corners})

    def edge_point(theta: float) -> tuple[float, float]:
        t = math.radians(theta)
        dx, dz = math.sin(t), -math.cos(t)
        best = 1e9
        for bound, d in ((ROOF_X, dx), (-ROOF_X, dx)):
            if abs(d) > 1e-9 and bound / d > 0:
                best = min(best, bound / d)
        for bound, d in ((ROOF_Z0, dz), (ROOF_Z1, dz)):
            if abs(d) > 1e-9 and bound / d > 0:
                best = min(best, bound / d)
        return dx * best, dz * best

    for k in range(len(angles)):
        a, b = angles[k], angles[(k + 1) % len(angles)]
        pa, pb = polar(hole, a, 0.0), polar(hole, b, 0.0)
        ea, eb = edge_point(a), edge_point(b)
        top = [v3(pa.x, y1, pa.z), v3(ea[0], y1, ea[1]), v3(eb[0], y1, eb[1]), v3(pb.x, y1, pb.z)]
        kit.quad(part, top if _up(top) else list(reversed(top)), ROOF)
        bottom = [v3(p.x, y0, p.z) for p in top]
        kit.quad(part, bottom if not _up(bottom) else list(reversed(bottom)), OAK)
        # The slab's outer edge (a fascia of the deck's boards) and the hole's cheek (concrete, the lantern's skirt).
        kit.quad(part, _facing([v3(ea[0], y0, ea[1]), v3(eb[0], y0, eb[1]), v3(eb[0], y1, eb[1]), v3(ea[0], y1, ea[1])],
                               v3((ea[0] + eb[0]) / 2, 0, (ea[1] + eb[1]) / 2)), DECK)
        kit.quad(part, _facing([v3(pa.x, y0, pa.z), v3(pb.x, y0, pb.z), v3(pb.x, y1, pb.z), v3(pa.x, y1, pa.z)],
                               -v3((pa.x + pb.x) / 2, 0, (pa.z + pb.z) / 2)), CONCRETE)


def _up(points) -> bool:
    a, b, c = points[0], points[1], points[2]
    return (b - a).cross(c - a).y > 0


def _facing(points, outward: Vector):
    a, b, c = points[0], points[1], points[2]
    return points if (b - a).cross(c - a).dot(outward) > 0 else list(reversed(points))


MODELS = {
    "council_hall": {
        "build": council_hall,
        "preview": {
            # From the boardwalk coming in: the stoa face on, the lantern over the roof.
            "camera": (7.0, 1.9, -27.0), "target": (0.0, 3.2, 0.0), "lens": 30.0,
            "ground": -0.06, "ground_size": 60.0, "ground_centre": (0.0, 0.0), "flat": 14.0, "water": -0.7,
            "rocks": [((-14.0, -0.6, 2.0), (3.5, 1.4, 3.0)), ((14.5, -0.7, 4.0), (3.0, 1.2, 2.6))],
            "lamp_power": 90.0, "sky": 0.7, "sky_rotation": 200.0, "exposure": -0.2,
        },
    },
}
