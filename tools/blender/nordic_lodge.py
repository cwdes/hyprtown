"""The lodge: the owner's home, where you arrive (docs/reference/nordic/round2/03_lodge_deck.jpg).

A low L, 24 x 16 m: the main wing (24 x 8 m, the living room) along the front, a back wing (9 x 8 m) behind its
west end. Board-formed concrete walls (the long west wall runs on past the glass as a fin to the roof's corner),
black timber on the back, floor-to-ceiling glass in thin black steel on the two sea sides (front -Z and east +X),
a thin roof with an oak soffit cantilevered 3 m over a wide deck, which wraps the east end and comes down to the
boardwalk by two timber stairs. Inside (a shell): oak floor and ceiling, a concrete fireplace mass with a hearth
bench, and on the inner concrete wall, facing the glass, a recessed frame for the live window: `WindowFrame`
(steel) and `WindowScreen` (a 3 x 1.8 m quad, UV 0..1 with v = 0 at its top, facing -Z) for the world's
ViewportTexture of Builder's bench.

The private wing (the owner's home base, DECISIONS 103) stands behind the main wing's south half, across a narrow
courtyard from the back wing, so the house is a U round it: a living room (the sofa facing the TV on a thick concrete
media wall, a linear fire set into that wall beside it) and, through the wall, the office (the desk facing the big
wall screen on the courtyard wall), both glazed full height to the south, the office to the west as well, under a roof
a little higher than the main one that cantilevers 2.4 m west past the office's glass, its north edge carried by the
courtyard wall running on as a fin. A doorway from the main room's window corner leads in. The screens themselves are
the world's (scripts/browser/screens.gd); the shell has only the walls they hang on.

Levels: floor 0, ceiling 3.2, roof top 3.62; the deck at -0.04; its stairs land at -0.94 (5 risers of 0.18 m);
the courtyard steps from the back wing's door land at -0.51. The walls go down to -1.6 so the building can sit
into uneven rock.
"""
from __future__ import annotations

import math

from nordic_kit import Kit, v3

CONCRETE = "nordic_concrete"
TIMBER = "nordic_timber_black"
OAK = "nordic_oak"
DECK = "nordic_deck"
STEEL = "nordic_steel_black"
ROOF = "nordic_roof"
SOOT = "nordic_soot"
LIGHT = "nordic_light_warm"

CEIL = 3.2
ROOF_TOP = 3.62
FOOT = -1.6
DECK_TOP = -0.04
STAIR_RISE = 0.18
STAIR_RISERS = 5
STAIR_TREAD = 0.32

# The window for the live view: the screen, its frame, the niche it sits in.
SCREEN = (3.0, 6.0, 0.75, 2.55)          # x0, x1, y0, y1 (3.0 x 1.8 m)
NICHE = (2.9, 6.1, 0.65, 2.65)
NICHE_DEPTH = 0.12

# The private wing, in the same frame: its courtyard wall (x 1.2..1.5, glass in the living room's part), its south
# glass at x 10.2 and west glass at z 9.6; the media wall between the living room and the office; the doorways from the
# main room (in the inner wall) and between the rooms (in the media wall); its ceiling and roof, and how far the roof
# reaches out west past the glass.
WING_X0, WING_X1 = 1.5, 10.2
WING_WALL = 1.2
WING_Z1 = 9.6
WING_CEIL = 3.5
WING_ROOF = 3.92
WING_ROOF_X = (1.2, 10.5)
WING_ROOF_Z = 12.0
MEDIA = (5.0, 5.45)
WING_DOOR = (8.4, 9.75)
MEDIA_DOOR = (8.6, 9.95)
DOOR_HEAD = 2.4
# The linear fire set into the media wall's living-room face: (x0, x1, y0, y1) of its slot, and how deep it goes.
FIRE_SLOT = (6.75, 8.15, 0.42, 0.78)
FIRE_DEPTH = 0.3


def shell(kit: Kit):
    s = "Shell"
    # Floor slab (oak on top), set inside the walls, and its recessed foundation.
    outline = [(-11.7, -8.06), (12.06, -8.06), (12.06, 0.0), (-3.0, 0.0), (-3.0, 7.7), (-11.7, 7.7)]
    kit.prism(s, outline, "y", -0.35, 0.0, CONCRETE, sides={"top": OAK}, floor_run="x")
    kit.box(s, (-11.7, FOOT, -7.8), (11.8, -0.35, 0.0), CONCRETE, bevel=0.0)
    kit.box(s, (-11.7, FOOT, 0.0), (-3.25, -0.35, 7.7), CONCRETE, bevel=0.0)

    # West wall: one long board-formed wall, running on past the glass as a fin under the roof's corner.
    kit.box(s, (-12.0, FOOT, -11.0), (-11.7, CEIL, 8.0), CONCRETE, bevel=0.025)
    kit.ties(s, "x", -12.0, -1, -10.9, 7.9, -0.3, CEIL - 0.1)
    kit.ties(s, "x", -11.7, 1, -10.9, 7.6, 0.1, CEIL - 0.1, avoid=[(-8.2, -7.8, -1, 4)])

    # Inner wall of the living room (concrete, black timber outside), with the niche for the live window.
    door = (WING_DOOR[0], WING_DOOR[1], 0.0, DOOR_HEAD)
    kit.wall(s, "z", 0.0, 0.3, -3.0, 12.0, FOOT, CEIL, CONCRETE, openings=[(NICHE[0], NICHE[1], NICHE[2], NICHE[3]), door])
    kit.box(s, (NICHE[0], NICHE[2], NICHE_DEPTH), (NICHE[1], NICHE[3], 0.3), CONCRETE, bevel=0.0)
    kit.ties(s, "z", 0.0, -1, -2.9, 11.9, 0.1, CEIL - 0.1, avoid=[(NICHE[0], NICHE[1], NICHE[2], NICHE[3]), door])
    # Outside it is clad in black timber, except where the private wing stands against it.
    cladding(kit, "z", 0.3, 1, -3.0, WING_WALL, -0.3, CEIL)
    cladding(kit, "z", 0.3, 1, WING_X1 + 0.06, 12.0, -0.3, CEIL)

    # Back wing: north wall (concrete, clad) with a ribbon window; its east side glazed onto the courtyard.
    ribbon = (-10.4, -4.6, 0.9, 2.3)
    kit.wall(s, "z", 7.7, 8.0, -11.7, -3.0, FOOT, CEIL, CONCRETE, openings=[ribbon])
    cladding(kit, "z", 8.0, 1, -12.0, -3.0, -0.3, CEIL, openings=[ribbon])
    kit.glazing("Glass", "Frames", "z", 7.85, ribbon[0], ribbon[1], ribbon[2], ribbon[3], mullions=(-7.5,),
                frame_d=0.1)
    kit.box(s, (-3.3, FOOT, 0.3), (-3.0, CEIL, 1.0), CONCRETE, bevel=0.02)

    # Partition between the wings: the fireplace mass, a wide opening to the back wing.
    kit.box(s, (-11.7, 0.0, 0.0), (-10.4, CEIL, 0.3), CONCRETE, bevel=0.02)
    kit.box(s, (-7.4, 0.0, 0.0), (-5.8, CEIL, 0.3), CONCRETE, bevel=0.02)
    kit.box(s, (-3.6, 0.0, 0.0), (-3.0, CEIL, 0.3), CONCRETE, bevel=0.02)
    fireplace(kit)

    # Roof: thin slab, oak soffit, black fascia, 3 m over the front deck and the east deck.
    # Over the private wing's width it stops at the inner wall, where the wing's own higher roof begins.
    # One slab (no seam across its top): its back edge notched where the wing's roof takes over.
    outline = [(-12.0, -11.0), (15.0, -11.0), (15.0, 0.6), (WING_ROOF_X[1], 0.6), (WING_ROOF_X[1], 0.0),
               (WING_ROOF_X[0], 0.0), (WING_ROOF_X[0], 0.6), (-12.0, 0.6)]
    kit.prism(s, outline, "y", CEIL, ROOF_TOP, TIMBER, sides={"top": ROOF, "bottom": OAK}, bevel=0.03, segments=2,
              floor_run="x")
    kit.box(s, (-12.0, CEIL, 0.6), (-2.4, ROOF_TOP, 8.4), TIMBER, sides={"top": ROOF, "bottom": OAK},
            bevel=0.03, floor_run="x")
    # The chimney through the roof.
    kit.box(s, (-9.6, ROOF_TOP - 0.05, -0.8), (-8.2, ROOF_TOP + 0.9, -0.1), CONCRETE, bevel=0.025)

    # The glass corner's steel post and a slim column under the roof's far corner.
    kit.box("Frames", (11.88, 0.0, -8.12), (12.12, CEIL, -7.88), STEEL, bevel=0.006, segments=1)
    kit.box("Frames", (14.68, DECK_TOP, -10.82), (14.82, CEIL, -10.68), STEEL, bevel=0.006, segments=1)


def cladding(kit: Kit, axis, c, sign, u0, u1, y0, y1, openings=()):
    """Black vertical timber on a wall face: a skin of boards and battens over it."""
    skin = 0.035
    kit.wall("Shell", axis, c, c + sign * skin, u0, u1, y0, y1, TIMBER, openings=openings, bevel=0.004,
             wall_run="v")
    face = c + sign * skin
    edges = [u0] + [x for o in openings for x in (o[0], o[1])] + [u1]
    for a, b in zip(edges[::2], edges[1::2]):
        kit.battens("Shell", axis, face, sign, a, b, y0, y1)
    for o in openings:
        kit.battens("Shell", axis, face, sign, o[0], o[1], y0, o[2] - 0.02)
        kit.battens("Shell", axis, face, sign, o[0], o[1], o[3] + 0.02, y1)


def fireplace(kit: Kit):
    s = "Shell"
    x0, x1, z0, z1 = -10.4, -7.4, -1.1, 0.3
    box = (-9.5, -8.3, 0.45, 1.25)       # the firebox mouth
    back = -0.6                          # its back wall
    kit.wall(s, "z", z0, back, x0, x1, 0.0, CEIL, CONCRETE, openings=[box])
    kit.box(s, (x0, 0.0, back), (x1, CEIL, z1), CONCRETE, bevel=0.0)
    kit.ties(s, "z", z0, -1, x0 + 0.1, x1 - 0.1, 1.5, CEIL - 0.1, du=0.75)
    # The firebox lining, sooted.
    a, b, y0, y1 = box
    e = 0.002
    kit.quad(s, ((b, y0, back - e), (a, y0, back - e), (a, y1, back - e), (b, y1, back - e)), SOOT)
    kit.quad(s, ((a + e, y0, z0), (a + e, y0, back), (a + e, y1, back), (a + e, y1, z0)), SOOT)
    kit.quad(s, ((b - e, y0, back), (b - e, y0, z0), (b - e, y1, z0), (b - e, y1, back)), SOOT)
    kit.quad(s, ((a, y1 - e, z0), (b, y1 - e, z0), (b, y1 - e, back), (a, y1 - e, back)), SOOT)
    kit.quad(s, ((a, y0 + e, back), (b, y0 + e, back), (b, y0 + e, z0), (a, y0 + e, z0)), SOOT)
    # The hearth bench in front of it.
    kit.box(s, (-11.0, 0.0, -1.6), (-6.8, 0.42, z0), CONCRETE, bevel=0.02)
    kit.marker("Marker_Fire", ((a + b) / 2, y0, (z0 + back) / 2), 0.0)


def wing(kit: Kit):
    """The private wing: the living room with the TV and the office with the wall screen (DECISIONS 103)."""
    s = "Shell"
    x0, x1, z1 = WING_X0, WING_X1, WING_Z1
    # Its floor, oak on a concrete slab, and the slab's foundation down into the rock, showing as a plinth under the glass.
    kit.box(s, (WING_WALL, -0.35, 0.3), (x1 + 0.06, 0.0, z1 + 0.06), CONCRETE, sides={"top": OAK}, bevel=0.0, floor_run="z")
    kit.box(s, (WING_WALL, FOOT, 0.3), (x1 + 0.06, -0.35, z1 + 0.06), CONCRETE, bevel=0.0)
    # The inner wall runs up to the wing's higher ceiling, its concrete bare on this side.
    kit.box(s, (WING_ROOF_X[0], CEIL, 0.0), (WING_ROOF_X[1], WING_CEIL, 0.3), CONCRETE, bevel=0.0)
    kit.ties(s, "z", 0.3, 1, x0 + 0.1, x1 - 0.1, 0.1, WING_CEIL - 0.1, du=0.9, avoid=[(WING_DOOR[0], WING_DOOR[1], 0.0, DOOR_HEAD)])

    # The courtyard wall: board-formed concrete from the media wall on past the office's glass, a fin under the roof's
    # cantilever. In the living room's part the courtyard side is glass.
    kit.box(s, (WING_WALL, FOOT, MEDIA[0]), (x0, WING_CEIL, WING_ROOF_Z), CONCRETE, bevel=0.025)
    kit.ties(s, "x", WING_WALL, -1, MEDIA[0] + 0.1, WING_ROOF_Z - 0.1, -0.3, WING_CEIL - 0.1)
    kit.ties(s, "x", x0, 1, MEDIA[1] + 0.1, z1 - 0.1, 0.1, WING_CEIL - 0.1, avoid=[(6.1, 8.8, 0.6, 2.3)])
    kit.glazing("Glass", "Frames", "x", WING_WALL + 0.15, 0.3, MEDIA[0], 0.0, WING_CEIL, mullions=(2.65,))

    # The media wall between the rooms: thick concrete, the TV's wall on the living room's side with the linear fire set
    # into it, the office's shelves on the other; a doorway by the south glass.
    fx0, fx1, fy0, fy1 = FIRE_SLOT
    kit.wall(s, "z", MEDIA[0], MEDIA[1], x0, x1 - 0.06, 0.0, WING_CEIL, CONCRETE,
             openings=[(MEDIA_DOOR[0], MEDIA_DOOR[1], 0.0, DOOR_HEAD), (fx0, fx1, fy0, fy1)])
    back = MEDIA[0] + FIRE_DEPTH
    kit.box(s, (fx0, fy0, back), (fx1, fy1, MEDIA[1]), CONCRETE, bevel=0.0)
    e = 0.002
    z0 = MEDIA[0]
    kit.quad(s, ((fx1, fy0, back - e), (fx0, fy0, back - e), (fx0, fy1, back - e), (fx1, fy1, back - e)), SOOT)
    kit.quad(s, ((fx0 + e, fy0, z0), (fx0 + e, fy0, back), (fx0 + e, fy1, back), (fx0 + e, fy1, z0)), SOOT)
    kit.quad(s, ((fx1 - e, fy0, back), (fx1 - e, fy0, z0), (fx1 - e, fy1, z0), (fx1 - e, fy1, back)), SOOT)
    kit.quad(s, ((fx0, fy1 - e, z0), (fx1, fy1 - e, z0), (fx1, fy1 - e, back), (fx0, fy1 - e, back)), SOOT)
    kit.quad(s, ((fx0, fy0 + e, back), (fx1, fy0 + e, back), (fx1, fy0 + e, z0), (fx0, fy0 + e, z0)), SOOT)
    # A steel lip round the slot's mouth, flush with the wall.
    for lo, hi in (((fx0 - 0.02, fy0 - 0.02, z0 - 0.006), (fx1 + 0.02, fy0, z0 + 0.01)),
                   ((fx0 - 0.02, fy1, z0 - 0.006), (fx1 + 0.02, fy1 + 0.02, z0 + 0.01)),
                   ((fx0 - 0.02, fy0, z0 - 0.006), (fx0, fy1, z0 + 0.01)), ((fx1, fy0, z0 - 0.006), (fx1 + 0.02, fy1, z0 + 0.01))):
        kit.box(s, lo, hi, STEEL, bevel=0.0)
    kit.marker("Marker_LinearFire", ((fx0 + fx1) / 2, fy0, (z0 + back) / 2), 0.0)
    kit.ties(s, "z", MEDIA[0], -1, x0 + 0.1, x1 - 0.2, 0.1, WING_CEIL - 0.1,
             avoid=[(MEDIA_DOOR[0], MEDIA_DOOR[1], 0.0, DOOR_HEAD), (fx0 - 0.1, fx1 + 0.1, fy0 - 0.1, fy1 + 0.1),
                    (3.4, 6.0, 0.55, 2.05)])
    kit.ties(s, "z", MEDIA[1], 1, x0 + 0.1, x1 - 0.2, 0.1, WING_CEIL - 0.1,
             avoid=[(MEDIA_DOOR[0], MEDIA_DOOR[1], 0.0, DOOR_HEAD)])

    # Glass full height to the south (both rooms) and to the west (the office), in thin black steel.
    kit.glazing("Glass", "Frames", "x", x1, 0.3, z1, 0.0, WING_CEIL, mullions=(2.75, (MEDIA[0] + MEDIA[1]) / 2, 7.45))
    kit.glazing("Glass", "Frames", "z", z1, x0, x1, 0.0, WING_CEIL, mullions=(3.7, 5.85, 8.0))
    kit.box("Frames", (x1 - 0.07, 0.0, z1 - 0.07), (x1 + 0.07, WING_CEIL, z1 + 0.07), STEEL, bevel=0.006, segments=1)

    # The roof: a thin slab with an oak soffit, a step over the main roof, out 2.4 m past the office's west glass.
    kit.box(s, (WING_ROOF_X[0], WING_CEIL, 0.0), (WING_ROOF_X[1], WING_ROOF, WING_ROOF_Z), TIMBER,
            sides={"top": ROOF, "bottom": OAK}, bevel=0.03, floor_run="z")

    # Warm light slots: along the inner wall over the sofa's back, and grazing the office's shelves.
    kit.box("Lights", (x0 + 0.3, WING_CEIL - 0.02, 0.36), (x1 - 0.3, WING_CEIL, 0.42), LIGHT, bevel=0.0)
    kit.box("Lights", (x0 + 0.3, WING_CEIL - 0.02, MEDIA[1] + 0.08), (MEDIA_DOOR[0] - 0.2, WING_CEIL, MEDIA[1] + 0.14), LIGHT,
            bevel=0.0)
    # Where the world hangs its screens (scripts/browser/screens.gd), each at the middle of the glass's back, facing out
    # into its room: the TV on the media wall, the office's big screen on the courtyard wall.
    kit.marker("Marker_Screen_living", (4.7, 1.3, MEDIA[0]), 0.0)
    kit.marker("Marker_Screen_office", (x0, 1.45, 7.45), -math.pi / 2)
    kit.marker("Lamp_6", (4.8, 2.9, 2.7), 0.0)
    kit.marker("Lamp_7", (4.1, 2.9, 7.45), 0.0)

    # Colliders: the floor and its foundation, the courtyard wall and fin, the glass, the media wall round its door.
    # (Flush with the courtyard glass's outer face where there is glass, so the slab leaves no ledge to jump onto.)
    kit.collide((WING_WALL + 0.09, FOOT, 0.3), (x1 + 0.06, 0.0, MEDIA[0]))
    kit.collide((WING_WALL, FOOT, MEDIA[0]), (x1 + 0.06, 0.0, z1 + 0.06))
    kit.collide((WING_WALL, FOOT, MEDIA[0]), (x0, WING_CEIL, WING_ROOF_Z))
    glass_collider(kit, "x", WING_WALL + 0.15, 0.3, MEDIA[0], [], WING_CEIL)
    glass_collider(kit, "x", x1, 0.3, z1, [], WING_CEIL)
    glass_collider(kit, "z", z1, x0, x1, [], WING_CEIL)
    kit.collide((x0, 0.0, MEDIA[0]), (MEDIA_DOOR[0], WING_CEIL, MEDIA[1]))
    kit.collide((MEDIA_DOOR[1], 0.0, MEDIA[0]), (x1, WING_CEIL, MEDIA[1]))
    kit.collide((MEDIA_DOOR[0], DOOR_HEAD, MEDIA[0]), (MEDIA_DOOR[1], WING_CEIL, MEDIA[1]))


def glass(kit: Kit):
    # Front: eight bays, the door slid open in the sixth (1.65 m clear) and stacked outside its neighbour.
    u0, u1 = -11.7, 11.88
    bay = (u1 - u0) / 8
    mullions = [u0 + k * bay for k in range(1, 8)]
    door = (mullions[4] + 0.03, mullions[4] + bay / 2 - 0.03)
    kit.glazing("Glass", "Frames", "z", -8.0, u0, u1, 0.0, CEIL, mullions=mullions, openings=[door], jambs=False)
    slid_panel(kit, "z", -8.09, mullions[4] + bay / 2 - 0.02, mullions[5] + 0.02)
    # East: three bays, the door slid open in the middle one.
    bay_e = 8.0 / 3
    mullions_e = [-8.0 + bay_e, -8.0 + 2 * bay_e]
    door_e = (mullions_e[0] + 0.03, mullions_e[0] + bay_e / 2 - 0.03)
    kit.glazing("Glass", "Frames", "x", 12.0, -7.88, 0.0, 0.0, CEIL, mullions=mullions_e, openings=[door_e],
                jambs=False)
    slid_panel(kit, "x", 12.09, mullions_e[0] + bay_e / 2 - 0.02, mullions_e[1] + 0.02)
    # The back wing's courtyard side: glass with a door to the north.
    door_c = (2.0, 3.4)
    kit.glazing("Glass", "Frames", "x", -3.06, 1.0, 7.7, 0.0, CEIL, mullions=(4.6,), openings=[door_c])
    for name, (a, b), axis, c in (("front", door, "z", -8.0), ("east", door_e, "x", 12.0), ("courtyard", door_c, "x", -3.06)):
        kit.marker(f"Marker_Door_{name}", ((a + b) / 2, 0.0, c) if axis == "z" else (c, 0.0, (a + b) / 2),
                   0.0 if axis == "z" else (-math.pi / 2 if c > 0 else math.pi / 2))

    # Colliders: the glass lines with their doorways open.
    glass_collider(kit, "z", -8.0, -11.7, 11.88, [door])
    glass_collider(kit, "x", 12.0, -8.0, 0.0, [door_e])
    glass_collider(kit, "x", -3.06, 1.0, 7.7, [door_c])


def slid_panel(kit: Kit, axis, c, ua, ub):
    """A sliding door panel pushed open: glass in a steel frame, stacked just outside a fixed pane."""
    w = 0.05
    members = ((ua, ua + w, 0.0, CEIL - 0.05), (ub - w, ub, 0.0, CEIL - 0.05), (ua, ub, 0.0, 0.07), (ua, ub, CEIL - 0.11, CEIL - 0.05))
    for a, b, y0, y1 in members:
        lo, hi = ((a, y0, c - 0.025), (b, y1, c + 0.025)) if axis == "z" else ((c - 0.025, y0, a), (c + 0.025, y1, b))
        kit.box("Frames", lo, hi, STEEL, bevel=0.004, segments=1)
    if axis == "z":
        corners = ((ua + w, 0.07, c), (ub - w, 0.07, c), (ub - w, CEIL - 0.11, c), (ua + w, CEIL - 0.11, c))
    else:
        corners = ((c, 0.07, ub - w), (c, 0.07, ua + w), (c, CEIL - 0.11, ua + w), (c, CEIL - 0.11, ub - w))
    kit.quad("Glass", corners, "nordic_glass", uvs=((0, 0), (1, 0), (1, 1), (0, 1)))


def glass_collider(kit: Kit, axis, c, u0, u1, openings, top=CEIL):
    edges = [u0] + [x for o in sorted(openings) for x in o] + [u1]
    for a, b in zip(edges[::2], edges[1::2]):
        if axis == "z":
            kit.collide((a, 0.0, c - 0.06), (b, top, c + 0.06))
        else:
            kit.collide((c - 0.06, 0.0, a), (c + 0.06, top, b))


def window(kit: Kit):
    """The recessed frame for the live window, on the inner concrete wall, facing the glass (-Z)."""
    x0, x1, y0, y1 = NICHE
    a0, a1, b0, b1 = SCREEN
    front, back = -0.02, NICHE_DEPTH
    for lo, hi in (((x0, y0, front), (x1, b0, back)), ((x0, b1, front), (x1, y1, back)),
                   ((x0, b0, front), (a0, b1, back)), ((a1, b0, front), (x1, b1, back))):
        kit.box("WindowFrame", lo, hi, STEEL, bevel=0.006, segments=1)
    z = NICHE_DEPTH - 0.02
    # Wound to face -Z; u runs left to right as seen from the room (from x1 to x0), v bottom to top here,
    # which the glTF export flips to v = 0 at the top.
    kit.quad("WindowScreen", ((a1, b0, z), (a0, b0, z), (a0, b1, z), (a1, b1, z)), "nordic_screen",
             uvs=((0, 0), (1, 0), (1, 1), (0, 1)))


def deck(kit: Kit):
    d = "Deck"
    front = (-11.7, 15.5, -13.0, -8.06)
    east = (12.06, 15.5, -8.06, 2.0)
    kit.boards(d, front[0], front[1], front[2], front[3], DECK_TOP, along="x")
    kit.boards(d, east[0], east[1], east[2], east[3], DECK_TOP, along="z")
    # Fascia boards round the open edges, posts under them.
    low = -0.32
    kit.box(d, (front[0], low, front[2] - 0.03), (front[1] + 0.03, DECK_TOP - 0.032, front[2]), DECK, bevel=0.004, segments=1)
    kit.box(d, (east[1], low, front[2] - 0.03), (east[1] + 0.03, DECK_TOP - 0.032, east[3]), DECK, bevel=0.004, segments=1,
            floor_run="z")
    kit.box(d, (east[0], low, east[3]), (east[1], DECK_TOP - 0.032, east[3] + 0.03), DECK, bevel=0.004, segments=1)
    for x in [front[0] + 0.4 + 2.4 * k for k in range(12)]:
        post(kit, x, front[2] + 0.1)
    for z in [front[2] + 2.4 * k for k in range(1, 7)]:
        post(kit, east[1] - 0.1, z)
    kit.collide((front[0], DECK_TOP - 0.2, front[2]), (front[1], DECK_TOP, front[3]))
    kit.collide((east[0], DECK_TOP - 0.2, east[2]), (east[1], DECK_TOP, east[3]))

    # Two timber stairs down to the boardwalk: south from the front deck, east from the east deck.
    foot = timber_stair(kit, "z", -1, 4.0, 8.0, front[2])
    kit.marker("Marker_StairFront", (6.0, DECK_TOP - STAIR_RISE * STAIR_RISERS, foot), 0.0)
    foot = timber_stair(kit, "x", 1, -6.0, -3.0, east[1])
    kit.marker("Marker_StairEast", (foot, DECK_TOP - STAIR_RISE * STAIR_RISERS, -4.5), -math.pi / 2)
    kit.marker("Marker_Arrival", (4.0, DECK_TOP, -10.6), 0.0)

    # Courtyard steps (concrete) from the back wing's door, down towards the island's north plots.
    kit.box("Shell", (-3.0, -0.6, 1.7), (-1.8, 0.0, 3.7), CONCRETE, bevel=0.015, floor_run="z")
    kit.collide((-3.0, -0.2, 1.7), (-1.8, 0.0, 3.7))
    foot = kit.steps("Shell", "x", 1, 1.7, 3.7, -1.8, 0.0, -0.51, 3, 0.3, CONCRETE)
    kit.marker("Marker_Courtyard", (foot, -0.51, 2.7), -math.pi / 2)


def post(kit: Kit, x, z):
    kit.box("Deck", (x - 0.06, FOOT, z - 0.06), (x + 0.06, -0.32, z + 0.06), TIMBER, bevel=0.006, segments=1, wall_run="v")


def timber_stair(kit: Kit, axis, sign, u0, u1, edge):
    """Timber steps down from a deck edge: solid treads clad in deck boards. Returns the foot along axis."""
    for k in range(1, STAIR_RISERS):
        top = DECK_TOP - k * STAIR_RISE
        a, b = edge + sign * (k - 1) * STAIR_TREAD, edge + sign * k * STAIR_TREAD
        lo_a, hi_a = min(a, b), max(a, b)
        if axis == "z":
            kit.box("Deck", (u0, -1.1, lo_a), (u1, top - 0.032, hi_a), DECK, bevel=0.004, segments=1)
            kit.boards("Deck", u0, u1, lo_a, hi_a, top, along="x", lengths=(u1 - u0, u1 - u0), stagger=False)
        else:
            kit.box("Deck", (lo_a, -1.1, u0), (hi_a, top - 0.032, u1), DECK, bevel=0.004, segments=1, floor_run="z")
            kit.boards("Deck", lo_a, hi_a, u0, u1, top, along="z", lengths=(u1 - u0, u1 - u0), stagger=False)
    foot = edge + sign * (STAIR_RISERS - 1) * STAIR_TREAD
    mid = (u0 + u1) / 2
    bottom = DECK_TOP - STAIR_RISE * STAIR_RISERS
    if axis == "z":
        kit.collide_ramp(v3(mid, bottom, foot), v3(mid, DECK_TOP, edge), u1 - u0)
    else:
        kit.collide_ramp(v3(foot, bottom, mid), v3(edge, DECK_TOP, mid), u1 - u0)
    return foot


def lights(kit: Kit):
    """Warm linear lights in the ceiling (emissive), and where the world should put real lamps."""
    l = "Lights"
    kit.box(l, (-11.4, CEIL - 0.02, -7.72), (11.6, CEIL, -7.66), LIGHT, bevel=0.0)
    kit.box(l, (-2.8, CEIL - 0.02, -0.34), (11.8, CEIL, -0.28), LIGHT, bevel=0.0)
    kit.box(l, (-11.4, CEIL - 0.02, 7.34), (-3.4, CEIL, 7.4), LIGHT, bevel=0.0)
    for i, (x, z) in enumerate(((-6.5, -4.0), (-0.5, -4.5), (5.0, -4.0), (10.0, -3.5), (-7.5, 4.0))):
        kit.marker(f"Lamp_{i + 1}", (x, 2.6, z), 0.0)


def colliders(kit: Kit):
    kit.collide((-11.7, -0.35, -8.06), (12.06, 0.0, 0.0))
    kit.collide((-11.7, -0.35, 0.0), (-3.0, 0.0, 7.7))
    kit.collide((-12.0, -0.35, -11.0), (-11.7, CEIL, 8.0))
    # The inner wall, round the doorway into the private wing.
    kit.collide((-3.0, 0.0, 0.0), (WING_DOOR[0], CEIL, 0.3))
    kit.collide((WING_DOOR[1], 0.0, 0.0), (12.0, CEIL, 0.3))
    kit.collide((WING_DOOR[0], DOOR_HEAD, 0.0), (WING_DOOR[1], CEIL, 0.3))
    # Its threshold: the floor under the wall's thickness, between this floor (to z 0) and the wing's (from z 0.3). Without
    # it the doorway was a 0.3 m slot down to the ground: the player's capsule rode over it, but it cut the walkers' mesh
    # there and left the whole wing off it, so nobody could walk into the living room or the office (2026-10-17).
    kit.collide((WING_DOOR[0], -0.35, 0.0), (WING_DOOR[1], 0.0, 0.3))
    kit.collide((-11.7, 0.0, 7.7), (-3.0, CEIL, 8.0))
    kit.collide((-3.3, 0.0, 0.3), (-3.0, CEIL, 1.0))
    kit.collide((-11.7, 0.0, 0.0), (-10.4, CEIL, 0.3))
    kit.collide((-10.4, 0.0, -1.1), (-7.4, CEIL, 0.3))
    kit.collide((-7.4, 0.0, 0.0), (-5.8, CEIL, 0.3))
    kit.collide((-3.6, 0.0, 0.0), (-3.0, CEIL, 0.3))
    kit.collide((-11.0, 0.0, -1.6), (-6.8, 0.42, -1.1))
    kit.collide((11.88, 0.0, -8.12), (12.12, CEIL, -7.88))
    kit.collide((14.68, DECK_TOP, -10.82), (14.82, CEIL, -10.68))


def lodge(kit: Kit):
    shell(kit)
    glass(kit)
    window(kit)
    wing(kit)
    deck(kit)
    lights(kit)
    colliders(kit)


MODELS = {
    "lodge": {
        "build": lodge,
        "preview": {
            # 03_lodge_deck.jpg: from the deck's east end, the glass on the left, the deck running on along it.
            "camera": (14.2, 1.62, -8.9), "target": (0.0, 0.3, -16.0), "lens": 22.0,
            "ground": -0.95, "ground_size": 50.0, "ground_centre": (2.0, 5.0), "flat": 13.5, "water": -1.7,
            "rocks": [((-6.0, -1.6, -18.0), (4.0, 1.6, 3.0)), ((3.0, -1.5, -19.5), (5.0, 1.3, 3.0)),
                      ((13.0, -1.4, -18.5), (4.5, 1.5, 3.5)), ((21.0, -1.5, -12.0), (3.5, 1.4, 5.0)),
                      ((-14.5, -1.2, -15.0), (3.0, 1.6, 4.0)), ((24.0, -1.6, 0.0), (4.0, 1.4, 6.0))],
            "lamp_power": 110.0, "sky": 0.7, "sky_rotation": 40.0, "exposure": -0.2,
            "extra": [{"name": "lodge_overview", "camera": (30.0, 15.0, -34.0), "target": (1.0, 0.0, -2.0), "lens": 30.0}],
        },
    },
}
