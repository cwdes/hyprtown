"""The Mason's hall: the Well (DECISIONS 193; the approach as 04_builders_hall_exterior.jpg still frames it).

30 x 12 m on its island, the door where the boardwalk arrives (+X end, as before). From the boardwalk: a low, short
glass bar at the door end (7.2 m under a 3.4 m oak soffit: the long table, the press, the plan shelves, close
together), and through the threshold the well room (22 m), a tall concrete room whose roof floats on a
band of clerestory glass right round, with a flat rooflight over the well in which the world lies at 1:18: the map is
the room, 8.6 by 6.6 m with its cliff relief at the west end in a concrete well with an oak rim at waist height, a
walkway round it (scripts/nordic/world_map.gd lays the map at Marker_ModelPlinth, the well's middle at the rim's
height). A loft along the back wall (three drafting boards) is reached by a stair along the far end, and a
balcony reaches out from it over the world's middle on a glass deck. Board-formed concrete, black steel, oak floors and
soffit, black timber on the far end and over the back toward the cliff.

Levels: floor 0; the bar's ceiling 3.4 and roof 3.85; the well room's walls 6.4, its roof slab 7.7 to 8.15; the loft
at 3.6; the well's rim at 0.95 over a floor at 0.55; the terrace at -0.03; its steps land at -0.67 (4 risers of 0.16).
"""
from __future__ import annotations

import math

from nordic_kit import Kit, v3

CONCRETE = "nordic_concrete"
FLOOR = "nordic_concrete_floor"
TIMBER = "nordic_timber_black"
OAK = "nordic_oak"
STEEL = "nordic_steel_black"
ROOF = "nordic_roof"
LIGHT = "nordic_light_warm"
GLASS = "nordic_glass"

FOOT = -1.4
TERRACE = -0.03
GLASS_Z = -5.0
BACK = 7.0             # the back wall's inner face (the hall's was 4.7): 2 m deeper, into the levelled pad
BAR_CEIL = 3.4         # the bar is low and short (7.2 m), so the threshold into the well room is a release
BAR_ROOF = 3.85
SPLIT = 7.5            # where the bar ends and the well room begins (x)
WALLS = 6.4            # the well room's walls stop here; the clerestory band runs from here to the roof
TALL = 7.7             # the well room's roof slab (its underside)
BLOCK_X = 10.0         # the concrete entrance block runs from here to the +X end
DOOR = (11.5, 13.0)    # the entrance doorway (1.5 m), in the block's front wall
DOOR_HEAD = 2.8
PANEL = 1.6            # its sliding glass door, pushed back inside towards the +X end
# The well: outer x0, x1, z0, z1, the parapet's top, its wall's thickness, its floor (the model's base sits on it).
# The map is the room: the world at 1:18 (155 by 118 m, its edges in open water: 8.6 by 6.6 m) with its cliff relief
# (1.3 m) at the west end, 0.2 m clear, in a hollow 10.34 by 6.96; the oak rim at waist height with a walkway round it
# (2.1 m to the glass, 2.2 m under the loft, 3.6 m to the threshold where the Mason's desk faces it).
WELL = (-7.07, 3.87, -2.78, 4.78, 0.95, 0.3, 0.55)   # its east rim 3.6 m from the threshold: in, and you are at it
ROOFLIGHT = (-6.4, 3.2, -1.9, 3.5)    # x0, x1, z0, z1 of the rooflight in the slab over the well
LOFT = 3.6             # the loft's floor
LOFT_Z = 3.6           # its front edge (it runs from here to the back wall)
LOFT_RETURN_Z = 0.9    # its return along the far end, where the stair lands
LOFT_RETURN_X = -13.4
STAIR_X = -14.5        # the stair along the far end wall, its wall side
STAIR_WIDTH = 1.1
STAIR_RISERS = 20
STAIR_RISE = 0.18
STAIR_RUN = 0.27       # 33.7 degrees (DECISIONS 63: no steeper than 37)
STAIR_FOOT_Z = -4.5
# The balcony: the loft reaches out over the world's middle (x0, x1, its end z), a steel frame with a glass deck.
BALCONY = (-2.35, -0.85, 0.3)
RAIL = 1.05


def hall(kit: Kit):
    s = "Shell"
    # Floor slab (honed concrete), the terrace along the glass, their foundation.
    kit.box(s, (-14.7, -0.35, -5.06), (SPLIT, 0.0, BACK), CONCRETE, sides={"top": OAK}, bevel=0.0, floor_run="x")
    kit.box(s, (SPLIT, -0.35, -5.06), (14.7, 0.0, BACK), CONCRETE, sides={"top": OAK}, bevel=0.0, floor_run="z")
    kit.box(s, (-14.7, -0.75, -7.0), (14.7, TERRACE, -5.06), CONCRETE, sides={"top": FLOOR}, bevel=0.02, floor_run="x")
    kit.box(s, (-14.7, FOOT, -6.75), (14.7, -0.75, BACK), CONCRETE, bevel=0.0)

    # ---- the bar (the door end): back wall, the +X end wall (a fin to the roof's front edge), the entrance block and
    # its door, the glass, the roof with its light slots.
    kit.box(s, (SPLIT, FOOT, BACK), (15.0, BAR_CEIL, BACK + 0.3), CONCRETE, bevel=0.025)
    kit.box(s, (14.7, FOOT, -7.0), (15.0, BAR_CEIL, BACK), CONCRETE, bevel=0.025)
    kit.ties(s, "z", BACK, -1, SPLIT + 0.2, 14.6, 0.1, BAR_CEIL - 0.1, du=0.833)
    kit.ties(s, "x", 15.0, 1, -6.9, BACK - 0.1, -0.6, BAR_CEIL - 0.1)
    kit.wall(s, "z", GLASS_Z - 0.3, GLASS_Z, BLOCK_X, 14.7, -0.75, BAR_CEIL, CONCRETE,
             openings=[(DOOR[0], DOOR[1], -1.0, DOOR_HEAD)])
    kit.ties(s, "z", GLASS_Z - 0.3, -1, BLOCK_X + 0.1, 14.6, 0.1, BAR_CEIL - 0.1,
             avoid=[(DOOR[0], DOOR[1], -1, DOOR_HEAD)])
    for lo, hi in (((DOOR[0], 0.0, GLASS_Z - 0.06), (DOOR[0] + 0.06, DOOR_HEAD, GLASS_Z)),
                   ((DOOR[1] - 0.06, 0.0, GLASS_Z - 0.06), (DOOR[1], DOOR_HEAD, GLASS_Z)),
                   ((DOOR[0], DOOR_HEAD - 0.06, GLASS_Z - 0.06), (DOOR[1], DOOR_HEAD, GLASS_Z))):
        kit.box("Frames", lo, hi, STEEL, bevel=0.004, segments=1)
    panel_z = GLASS_Z + 0.08
    p0, p1 = DOOR[1] - 0.02, DOOR[1] - 0.02 + PANEL
    for a, b, y0, y1 in ((p0, p0 + 0.06, 0.0, DOOR_HEAD - 0.06), (p1 - 0.06, p1, 0.0, DOOR_HEAD - 0.06),
                         (p0, p1, 0.0, 0.06), (p0, p1, DOOR_HEAD - 0.12, DOOR_HEAD - 0.06)):
        kit.box("Frames", (a, y0, panel_z - 0.025), (b, y1, panel_z + 0.025), STEEL, bevel=0.004, segments=1)
    kit.quad("Glass", ((p1 - 0.06, 0.06, panel_z), (p0 + 0.06, 0.06, panel_z),
                       (p0 + 0.06, DOOR_HEAD - 0.12, panel_z), (p1 - 0.06, DOOR_HEAD - 0.12, panel_z)),
             GLASS, uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
    bays = 2
    width = (BLOCK_X - SPLIT) / bays
    kit.glazing("Glass", "Frames", "z", GLASS_Z, SPLIT, BLOCK_X, 0.0, BAR_CEIL,
                mullions=[SPLIT + k * width for k in range(1, bays)], frame_d=0.14)
    kit.box(s, (SPLIT - 0.3, BAR_CEIL, -7.0), (15.0, BAR_ROOF, BACK + 0.6), TIMBER,
            sides={"top": ROOF, "bottom": OAK}, bevel=0.03, floor_run="x")
    for z in (-2.6, 2.0):
        kit.box("Lights", (SPLIT + 0.4, BAR_CEIL - 0.02, z - 0.03), (14.2, BAR_CEIL, z + 0.03), LIGHT, bevel=0.0)

    # ---- the well room: a tall concrete box whose walls stop short of its roof; the clerestory band right round under
    # a roof slab that floats on it; the front keeps the bar's glass line with a deep concrete band over it; the far
    # end and the upper back (toward the cliff) in black timber.
    kit.box(s, (-15.0, FOOT, BACK), (SPLIT, 2.2, BACK + 0.3), CONCRETE, bevel=0.025)
    kit.box(s, (-15.0, 2.2, BACK), (SPLIT, WALLS, BACK + 0.3), CONCRETE, bevel=0.0)
    kit.box(s, (-15.0, FOOT, -5.06), (-14.7, WALLS, BACK), CONCRETE, bevel=0.025)
    kit.box(s, (-15.0, BAR_CEIL - 0.02, -5.3), (SPLIT, WALLS, -5.0), CONCRETE, bevel=0.025)       # the band over the glass
    kit.box(s, (SPLIT - 0.3, BAR_ROOF, -5.3), (SPLIT, WALLS, BACK + 0.3), CONCRETE, bevel=0.025)  # over the bar's roof
    kit.ties(s, "z", GLASS_Z - 0.3, -1, -14.6, SPLIT - 0.1, BAR_CEIL + 0.2, WALLS - 0.2, du=0.833)
    kit.ties(s, "z", BACK, -1, -14.6, SPLIT - 0.1, 0.1, WALLS - 0.1, du=0.833)
    kit.ties(s, "z", BACK + 0.3, 1, -14.6, SPLIT - 0.1, -0.6, 2.0, du=0.833)
    kit.ties(s, "x", -15.0, 1, -4.9, BACK - 0.1, 0.1, WALLS - 0.1)
    kit.glazing("Glass", "Frames", "z", GLASS_Z, -14.7, SPLIT, 0.0, BAR_CEIL - 0.02,
                mullions=[-14.7 + k * ((SPLIT + 14.7) / 8) for k in range(1, 8)], frame_d=0.14)
    skin = 0.035
    kit.box(s, (-15.0 - skin, -0.6, -5.2), (-15.0, WALLS, BACK + 0.3), TIMBER, bevel=0.004, wall_run="v")
    kit.battens(s, "x", -15.0 - skin, -1, -5.2, BACK + 0.3, -0.6, WALLS)
    kit.box(s, (-15.0 - skin, 2.2, BACK + 0.3), (SPLIT, WALLS, BACK + 0.3 + skin), TIMBER, bevel=0.004, wall_run="v")
    kit.battens(s, "z", BACK + 0.3 + skin, 1, -15.0, SPLIT, 2.2, WALLS)
    # The clerestory: glass in slim steel right round between the walls' top and the roof; slim steel columns at the
    # corners carry the slab.
    kit.glazing("Glass", "Frames", "z", GLASS_Z - 0.15, -14.85, SPLIT - 0.15, WALLS, TALL,
                mullions=[-14.85 + k * 2.35 for k in range(1, 10)], frame_d=0.1, sill=0.06, head=0.06)
    kit.glazing("Glass", "Frames", "z", BACK + 0.15, -14.85, SPLIT - 0.15, WALLS, TALL,
                mullions=[-14.85 + k * 2.35 for k in range(1, 10)], frame_d=0.1, sill=0.06, head=0.06)
    kit.glazing("Glass", "Frames", "x", -14.85, GLASS_Z - 0.15, BACK + 0.15, WALLS, TALL, mullions=[-2.0, 1.0, 4.0], frame_d=0.1, sill=0.06, head=0.06)
    kit.glazing("Glass", "Frames", "x", SPLIT - 0.15, GLASS_Z - 0.15, BACK + 0.15, WALLS, TALL, mullions=[-2.0, 1.0, 4.0], frame_d=0.1, sill=0.06, head=0.06)
    for x in (-14.6, SPLIT - 0.4):
        for z in (GLASS_Z + 0.25, BACK - 0.25):
            kit.box(s, (x - 0.08, WALLS - 0.3, z - 0.08), (x + 0.08, TALL, z + 0.08), STEEL, bevel=0.004, segments=1)
    # The floating roof slab with the rooflight cut over the well, its upstand and flat glass.
    lx0, lx1, lz0, lz1 = ROOFLIGHT
    for lo, hi in (((-16.0, TALL, -7.0), (SPLIT + 0.3, TALL + 0.45, lz0)), ((-16.0, TALL, lz1), (SPLIT + 0.3, TALL + 0.45, BACK + 0.9)),
                   ((-16.0, TALL, lz0), (lx0, TALL + 0.45, lz1)), ((lx1, TALL, lz0), (SPLIT + 0.3, TALL + 0.45, lz1))):
        kit.box(s, lo, hi, TIMBER, sides={"top": ROOF, "bottom": OAK}, bevel=0.03, floor_run="x")
    top_y = TALL + 0.45
    for lo, hi in (((lx0 - 0.25, top_y, lz0 - 0.25), (lx1 + 0.25, top_y + 0.4, lz0)), ((lx0 - 0.25, top_y, lz1), (lx1 + 0.25, top_y + 0.4, lz1 + 0.25)),
                   ((lx0 - 0.25, top_y, lz0), (lx0, top_y + 0.4, lz1)), ((lx1, top_y, lz0), (lx1 + 0.25, top_y + 0.4, lz1))):
        kit.box(s, lo, hi, STEEL, bevel=0.006, segments=1)
    kit.quad("Glass", ((lx0, top_y + 0.38, lz0), (lx1, top_y + 0.38, lz0), (lx1, top_y + 0.38, lz1), (lx0, top_y + 0.38, lz1)), GLASS,
             uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
    kit.beam("Frames", (lx0, top_y + 0.36, (lz0 + lz1) / 2), (lx1, top_y + 0.36, (lz0 + lz1) / 2), 0.08, 0.06, STEEL)
    kit.beam("Frames", ((lx0 + lx1) / 2, top_y + 0.36, lz0), ((lx0 + lx1) / 2, top_y + 0.36, lz1), 0.08, 0.06, STEEL)

    # ---- the well: a concrete parapet round a hollow the world lies in, its top an oak rim to lean on; the map is laid
    # at Marker_ModelPlinth (its middle, at the rim's height) by the bake, with its own birch block in the hollow.
    wx0, wx1, wz0, wz1, top, t, floor = WELL
    for lo, hi in (((wx0, 0.0, wz0), (wx1, top - 0.05, wz0 + t)), ((wx0, 0.0, wz1 - t), (wx1, top - 0.05, wz1)),
                   ((wx0, 0.0, wz0), (wx0 + t, top - 0.05, wz1)), ((wx1 - t, 0.0, wz0), (wx1, top - 0.05, wz1))):
        kit.box(s, lo, hi, CONCRETE, bevel=0.02)
    kit.box(s, (wx0 + t, 0.0, wz0 + t), (wx1 - t, floor, wz1 - t), CONCRETE, bevel=0.0)
    for lo, hi in (((wx0 - 0.03, top - 0.05, wz0 - 0.03), (wx1 + 0.03, top, wz0 + t)), ((wx0 - 0.03, top - 0.05, wz1 - t), (wx1 + 0.03, top, wz1 + 0.03)),
                   ((wx0 - 0.03, top - 0.05, wz0), (wx0 + t, top, wz1)), ((wx1 - t, top - 0.05, wz0), (wx1 + 0.03, top, wz1))):
        kit.box(s, lo, hi, OAK, bevel=0.01)
    kit.marker("Marker_ModelPlinth", ((wx0 + wx1) / 2, top, (wz0 + wz1) / 2), 0.0)
    # The rim's two edges, as corner pairs: the hollow's edge (inner) and the oak's outer edge. The bake engraves the
    # homes' names on the band between them; the studio stands the Mason at the outer edge.
    kit.marker("Marker_WellInner_A", (wx0 + t, top, wz0 + t), 0.0)
    kit.marker("Marker_WellInner_B", (wx1 - t, top, wz1 - t), 0.0)
    kit.marker("Marker_WellOuter_A", (wx0 - 0.03, top, wz0 - 0.03), 0.0)
    kit.marker("Marker_WellOuter_B", (wx1 + 0.03, top, wz1 + 0.03), 0.0)
    # Nobody walks or jumps into the world: the whole well is solid to the player, higher than a hop.
    kit.collide((wx0 - 0.03, 0.0, wz0 - 0.03), (wx1 + 0.03, 1.55, wz1 + 0.03))

    # ---- the loft along the back wall (the drafting loft), its return along the far end where the stair lands, its
    # steel edge and rails, the stair up the far end, and the gantry across the well to the front glass.
    kit.box(s, (-14.7, LOFT - 0.28, LOFT_Z), (SPLIT, LOFT, BACK), CONCRETE, sides={"top": OAK}, bevel=0.015)
    kit.box(s, (-14.7, LOFT - 0.28, LOFT_RETURN_Z), (LOFT_RETURN_X, LOFT, LOFT_Z), CONCRETE, sides={"top": OAK}, bevel=0.015)
    kit.box(s, (LOFT_RETURN_X, LOFT - 0.4, LOFT_Z - 0.06), (SPLIT, LOFT, LOFT_Z), STEEL, bevel=0.004)
    kit.box(s, (LOFT_RETURN_X - 0.06, LOFT - 0.4, LOFT_RETURN_Z), (LOFT_RETURN_X, LOFT, LOFT_Z), STEEL, bevel=0.004)
    bx0, bx1, bz = BALCONY
    rail(kit, (LOFT_RETURN_X, LOFT, LOFT_Z - 0.03), (bx0, LOFT, LOFT_Z - 0.03))
    rail(kit, (bx1, LOFT, LOFT_Z - 0.03), (SPLIT, LOFT, LOFT_Z - 0.03))
    rail(kit, (LOFT_RETURN_X - 0.03, LOFT, LOFT_RETURN_Z), (LOFT_RETURN_X - 0.03, LOFT, LOFT_Z))
    kit.collide((-14.7, LOFT - 0.3, LOFT_Z), (SPLIT, LOFT, BACK))
    kit.collide((-14.7, LOFT - 0.3, LOFT_RETURN_Z), (LOFT_RETURN_X, LOFT, LOFT_Z))
    # The balcony: the loft reaches out over the world's middle on two steel beams, its deck a sheet of glass between
    # them so the rim below keeps its view, railed both sides and at its end; from its end rail the whole world lies
    # straight below (Marker_Gantry: where the Mason stands there).
    for x in (bx0, bx1 - 0.08):
        kit.box(s, (x, LOFT - 0.26, bz), (x + 0.08, LOFT - 0.02, LOFT_Z), STEEL, bevel=0.004, segments=1)
    kit.box(s, (bx0, LOFT - 0.26, bz), (bx1, LOFT - 0.02, bz + 0.08), STEEL, bevel=0.004, segments=1)
    kit.beam("Frames", (bx0 + 0.08, LOFT - 0.05, bz + 0.08), (bx1 - 0.08, LOFT - 0.05, bz + 0.08), 0.04, 0.03, STEEL)
    kit.quad("Glass", ((bx0 + 0.08, LOFT - 0.03, bz + 0.08), (bx1 - 0.08, LOFT - 0.03, bz + 0.08),
                       (bx1 - 0.08, LOFT - 0.03, LOFT_Z), (bx0 + 0.08, LOFT - 0.03, LOFT_Z)), GLASS,
             uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
    rail(kit, (bx0, LOFT, bz), (bx0, LOFT, LOFT_Z))
    rail(kit, (bx1, LOFT, bz), (bx1, LOFT, LOFT_Z))
    rail(kit, (bx0, LOFT, bz), (bx1, LOFT, bz))
    kit.collide((bx0, LOFT - 0.26, bz), (bx1, LOFT, LOFT_Z))
    # The stair: along the far end wall from the floor by the glass up to the loft's return.
    stair(kit, s, (STAIR_X, 0.0, STAIR_FOOT_Z), STAIR_WIDTH, STAIR_RISERS, STAIR_RISE, STAIR_RUN)
    kit.marker("Marker_StairUp", (STAIR_X + STAIR_WIDTH / 2, 0.0, STAIR_FOOT_Z - 0.6), 0.0)
    kit.marker("Marker_Loft", (-6.0, LOFT, (LOFT_Z + BACK) / 2), 0.0)
    kit.marker("Marker_Gantry", ((bx0 + bx1) / 2, LOFT, bz + 0.2), 0.0)

    # Steps from the terrace down to the boardwalk, in front of the doorway; the layout's markers.
    foot = kit.steps(s, "z", -1, DOOR[0] - 0.5, DOOR[1] + 0.5, -7.0, TERRACE, -0.67, 4, 0.3, CONCRETE)
    kit.marker("Marker_StairFoot", ((DOOR[0] + DOOR[1]) / 2, -0.67, foot), 0.0)
    kit.marker("Marker_Entrance", ((DOOR[0] + DOOR[1]) / 2, TERRACE, GLASS_Z - 0.8), math.pi)

    # Lamps: the bar's two, the well room's three high up, two under the loft.
    for i, (x, y, z) in enumerate(((12.0, 3.1, -0.6), (9.0, 3.1, -0.6), (0.0, 6.4, 1.0), (-6.5, 6.6, 1.0), (-12.0, 6.4, 1.0),
                                   (-3.0, 3.1, 5.4), (-10.5, 3.1, 5.4))):
        kit.marker(f"Lamp_{i + 1}", (x, y, z), 0.0)

    # Colliders: the floor and terrace, the walls, the glass line.
    kit.collide((-14.7, -0.35, -5.06), (14.7, 0.0, BACK))
    kit.collide((-14.7, -0.4, -7.0), (14.7, TERRACE, -5.06))
    kit.collide((-15.0, 0.0, BACK), (15.0, TALL, BACK + 0.3))
    kit.collide((14.7, -0.75, -7.0), (15.0, BAR_CEIL, BACK))
    kit.collide((-15.0, 0.0, -5.06), (-14.7, TALL, BACK))
    kit.collide((BLOCK_X, 0.0, GLASS_Z - 0.3), (DOOR[0], BAR_CEIL, GLASS_Z))
    kit.collide((DOOR[1], 0.0, GLASS_Z - 0.3), (14.7, BAR_CEIL, GLASS_Z))
    kit.collide((-14.7, 0.0, GLASS_Z - 0.07), (BLOCK_X, TALL, GLASS_Z + 0.07))
    kit.collide((SPLIT - 0.3, BAR_ROOF, -5.3), (SPLIT, WALLS, BACK))


def rail(kit: Kit, a, b, height=RAIL):
    """A slim black steel rail: a handrail and two wires on posts every ~1.4 m, and a collider 4 m tall over its floor
    so no hop lands on it (NORDIC_LAYOUT: the rails' colliders)."""
    a, b = v3(*a), v3(*b)
    kit.beam("Rails", (a.x, a.y + height, a.z), (b.x, b.y + height, b.z), 0.04, 0.03, STEEL)
    length = (b - a).length
    count = max(1, int(length / 1.4))
    for k in range(count + 1):
        p = a + (b - a) * (k / count)
        kit.box("Rails", (p.x - 0.015, p.y, p.z - 0.015), (p.x + 0.015, p.y + height, p.z + 0.015), STEEL, bevel=0.003, segments=1)
    for h in (0.35, 0.7):
        kit.beam("Rails", (a.x, a.y + h, a.z), (b.x, b.y + h, b.z), 0.012, 0.012, STEEL)
    kit.collide_beam((a.x, a.y + 2.0, a.z), (b.x, b.y + 2.0, b.z), 0.06, 4.0)


def stair(kit: Kit, part: str, foot, width: float, risers: int, rise: float, run: float):
    """A straight steel stair with oak treads climbing +Z from foot (its wall side at foot.x), a rail on its open side,
    a ramp collider along its nosings (DECISIONS 63) and the rail's tall collider."""
    foot = v3(*foot)
    for k in range(risers):
        y = foot.y + (k + 1) * rise
        z0 = foot.z + k * run
        kit.box(part, (foot.x, y - 0.04, z0), (foot.x + width, y, z0 + run), OAK, bevel=0.006, segments=1)
        kit.box(part, (foot.x, y - rise, z0 + run - 0.03), (foot.x + width, y - 0.04, z0 + run), STEEL, bevel=0.0)
    head = v3(foot.x, foot.y + risers * rise, foot.z + risers * run)
    for x in (foot.x + 0.02, foot.x + width - 0.06):
        kit.beam(part, (x, foot.y + 0.05, foot.z), (x, head.y - 0.1, head.z), 0.04, 0.28, STEEL, up=(0, 1, 0))
    rail(kit, (foot.x + width, foot.y, foot.z), (foot.x + width, head.y, head.z))
    kit.collide_ramp((foot.x + width / 2, foot.y, foot.z), (foot.x + width / 2, head.y, head.z), width)


MODELS = {
    "builders_hall": {
        "build": hall,
        "preview": {
            # 04_builders_hall_exterior.jpg: low over the water, the entrance block on the left, the glass
            # running away to the right.
            "camera": (21.0, 0.6, -23.0), "target": (1.0, 1.6, -3.0), "lens": 24.0,
            "ground": -0.67, "ground_size": 50.0, "ground_centre": (0.0, 0.0), "flat": 16.5, "water": -1.3,
            "rocks": [((-6.0, -1.3, -11.5), (5.0, 1.0, 3.0)), ((5.0, -1.4, -12.5), (4.0, 1.0, 2.6)),
                      ((-17.0, -1.2, -9.0), (4.0, 1.4, 4.0)), ((19.5, -1.3, -6.0), (3.0, 1.0, 4.0)),
                      ((-21.0, -1.0, 2.0), (4.0, 2.0, 6.0)), ((22.0, -1.2, 4.0), (4.0, 1.6, 5.0))],
            "lamp_power": 160.0, "sky": 0.7, "sky_rotation": 120.0, "exposure": -0.2,
        },
    },
}
