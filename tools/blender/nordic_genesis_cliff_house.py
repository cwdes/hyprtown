"""Genesis's cliff house, on the ledge high on the cliff (docs/reference/nordic/round2/README.md).

Small, bookish and a little mythic, 9 x 7 m, with the same Nordic outside as every home. Two volumes: a low
library room (5.7 x 7 m, 3.4 m inside) whose glass front is set back 0.9 m inside a deep concrete frame (floor,
roof, the clad west wall and the tower), like the lit niche in the cliff in 04; and beside it a taller reading
room, a concrete monolith (6.2 m inside, a parapet to 6.65), with one tall narrow window in front and a slit in
its east side. The two open into each other. Black timber on the library's west and back walls; the west door
(1.3 m) is where the cliff stair's landing arrives. Inside (a shell): oak floor and ceilings, concrete walls for
the books, the map and the reading table (furnished later).

Levels: floor 0; the terrace inside the frame at -0.02.
"""
from __future__ import annotations

import math

from nordic_kit import Kit

CONCRETE = "nordic_concrete"
TIMBER = "nordic_timber_black"
OAK = "nordic_oak"
STEEL = "nordic_steel_black"
ROOF = "nordic_roof"
LIGHT = "nordic_light_warm"

CEIL = 3.4
ROOF_TOP = 3.85
TOWER_CEIL = 6.2
TOWER_TOP = 6.65
FOOT = -1.2
SPLIT = 1.3          # the library runs from -4.5 to here, the reading room from here to 4.5
GLASS_Z = -2.6       # the library's glass, set back inside its frame
WEST_DOOR = (0.0, 1.3)
TALL = (2.7, 3.4, 0.9, 5.6)   # the reading room's tall window: x0, x1, y0, y1


def cliff_house(kit: Kit):
    s = "Shell"
    # Floor: oak inside, concrete on the terrace inside the frame; foundation under.
    kit.box(s, (-4.2, -0.35, GLASS_Z - 0.06), (SPLIT, 0.0, 3.2), CONCRETE, sides={"top": OAK}, bevel=0.0)
    kit.box(s, (-4.2, -0.4, -3.5), (SPLIT, -0.02, GLASS_Z - 0.06), CONCRETE, bevel=0.015)
    kit.box(s, (SPLIT + 0.3, -0.35, -3.2), (4.2, 0.0, 3.2), CONCRETE, sides={"top": OAK}, bevel=0.0)
    kit.box(s, (-4.2, FOOT, -3.3), (4.2, -0.4, 3.2), CONCRETE, bevel=0.0)

    # The library: west wall (the frame's side, with the door), back wall, both clad outside.
    kit.wall(s, "x", -4.5, -4.2, -3.5, 3.5, FOOT, CEIL, CONCRETE, openings=[(WEST_DOOR[0], WEST_DOOR[1], 0.0, 2.4)])
    kit.wall(s, "x", -4.535, -4.5, -3.5, 3.535, -0.4, CEIL, TIMBER, openings=[(WEST_DOOR[0], WEST_DOOR[1], 0.0, 2.4)],
             bevel=0.004, wall_run="v")
    for a, b in ((-3.5, WEST_DOOR[0]), (WEST_DOOR[1], 3.535)):
        kit.battens(s, "x", -4.535, -1, a, b, -0.4, CEIL)
    kit.battens(s, "x", -4.535, -1, WEST_DOOR[0], WEST_DOOR[1], 2.42, CEIL)
    kit.box(s, (-4.2, FOOT, 3.2), (SPLIT, CEIL, 3.5), CONCRETE, bevel=0.02)
    kit.box(s, (-4.5, -0.4, 3.5), (SPLIT, CEIL, 3.535), TIMBER, bevel=0.004, wall_run="v")
    kit.battens(s, "z", 3.535, 1, -4.5, SPLIT, -0.4, CEIL)
    kit.ties(s, "x", -4.2, 1, -2.5, 3.1, 0.1, CEIL - 0.1, avoid=[(WEST_DOOR[0], WEST_DOOR[1], 0, 2.4)])
    kit.ties(s, "z", 3.2, -1, -4.1, SPLIT - 0.1, 0.1, CEIL - 0.1)
    # The frame: the library's roof, with a deep downstand at its front edge, over the recessed glass.
    kit.box(s, (-4.8, CEIL, -3.5), (SPLIT, ROOF_TOP, 3.85), CONCRETE, sides={"top": ROOF, "bottom": OAK}, bevel=0.03,
            floor_run="x")
    kit.box(s, (-4.5, CEIL - 0.35, -3.5), (SPLIT, CEIL, -3.15), CONCRETE, bevel=0.02)
    door = (-2.42, -0.58)
    kit.glazing("Glass", "Frames", "z", GLASS_Z, -4.2, SPLIT, 0.0, CEIL - 0.0, mullions=(-2.45, -0.55),
                openings=[door], frame_d=0.12)

    # The reading room: a concrete monolith with a parapet, open to the library on its west side.
    opening = (-1.0, 1.2, 0.0, 2.8)
    kit.wall(s, "x", SPLIT, SPLIT + 0.3, -3.5, 3.5, FOOT, TOWER_TOP, CONCRETE, openings=[opening])
    kit.wall(s, "z", -3.5, -3.2, SPLIT + 0.3, 4.5, FOOT, TOWER_TOP, CONCRETE, openings=[TALL])
    slit = (-0.2, 0.25, 1.2, 5.2)
    kit.wall(s, "x", 4.2, 4.5, -3.2, 3.5, FOOT, TOWER_TOP, CONCRETE, openings=[slit])
    kit.box(s, (SPLIT + 0.3, FOOT, 3.2), (4.2, TOWER_TOP, 3.5), CONCRETE, bevel=0.02)
    kit.box(s, (SPLIT + 0.3, TOWER_CEIL, -3.2), (4.2, TOWER_CEIL + 0.3, 3.2), CONCRETE,
            sides={"top": ROOF, "bottom": OAK}, bevel=0.0, floor_run="z")
    kit.ties(s, "z", -3.5, -1, SPLIT + 0.05, 4.45, -0.3, TOWER_TOP - 0.15, du=0.8, avoid=[TALL])
    kit.ties(s, "x", 4.5, 1, -3.4, 3.4, -0.3, TOWER_TOP - 0.15, avoid=[(slit[0], slit[1], slit[2], slit[3])])
    kit.ties(s, "x", SPLIT, -1, -3.4, 3.4, ROOF_TOP + 0.1, TOWER_TOP - 0.15)
    kit.ties(s, "z", 3.5, 1, SPLIT + 0.05, 4.45, ROOF_TOP + 0.1, TOWER_TOP - 0.15, du=0.8)
    kit.ties(s, "z", -3.2, 1, SPLIT + 0.35, 4.15, 0.1, TOWER_CEIL - 0.1, du=0.7, avoid=[TALL])
    # The tall window and the slit: glass set deep, near the inside face.
    kit.glazing("Glass", "Frames", "z", -3.27, TALL[0], TALL[1], TALL[2], TALL[3], transoms=(TALL[2] + 2.35,),
                frame_w=0.05, frame_d=0.08)
    kit.glazing("Glass", "Frames", "x", 4.27, slit[0], slit[1], slit[2], slit[3], frame_w=0.04, frame_d=0.08)

    # Light: a line along the library's glass, and one high in the reading room (light from above).
    kit.box("Lights", (-4.0, CEIL - 0.02, GLASS_Z + 0.3), (1.1, CEIL, GLASS_Z + 0.36), LIGHT, bevel=0.0)
    kit.box("Lights", (SPLIT + 0.45, TOWER_CEIL - 0.02, 2.9), (4.05, TOWER_CEIL, 2.96), LIGHT, bevel=0.0)
    for i, (x, y, z) in enumerate(((-1.6, 2.8, 0.6), (2.9, 4.8, 0.4), (2.9, 2.2, 1.6))):
        kit.marker(f"Lamp_{i + 1}", (x, y, z), 0.0)
    kit.marker("Marker_Entrance", (-5.3, 0.0, (WEST_DOOR[0] + WEST_DOOR[1]) / 2), -math.pi / 2)
    kit.marker("Marker_Terrace", ((door[0] + door[1]) / 2, -0.02, -3.1), math.pi)

    # Colliders.
    kit.collide((-4.2, -0.35, -3.5), (SPLIT + 0.3, 0.0, 3.2))
    kit.collide((SPLIT + 0.3, -0.35, -3.2), (4.2, 0.0, 3.2))
    for lo, hi in (((-4.55, 0.0, -3.5), (-4.2, CEIL, WEST_DOOR[0])), ((-4.55, 0.0, WEST_DOOR[1]), (-4.2, CEIL, 3.5)),
                   ((-4.2, 0.0, 3.2), (SPLIT, CEIL, 3.55)), ((SPLIT, 0.0, -3.5), (SPLIT + 0.3, TOWER_TOP, opening[0])),
                   ((SPLIT, 0.0, opening[1]), (SPLIT + 0.3, TOWER_TOP, 3.5)), ((SPLIT + 0.3, 0.0, -3.5), (4.5, TOWER_TOP, -3.2)),
                   ((4.2, 0.0, -3.2), (4.5, TOWER_TOP, 3.5)), ((SPLIT + 0.3, 0.0, 3.2), (4.2, TOWER_TOP, 3.5)),
                   ((-4.2, 0.0, GLASS_Z - 0.06), (door[0], CEIL, GLASS_Z + 0.06)),
                   ((door[1], 0.0, GLASS_Z - 0.06), (SPLIT, CEIL, GLASS_Z + 0.06))):
        kit.collide(lo, hi)


MODELS = {
    "genesis_cliff_house": {
        "build": cliff_house,
        "preview": {
            # No reference of its own: from the ledge's edge, a little below, the frame and the reading room.
            "camera": (-8.8, 0.9, -12.5), "target": (0.4, 2.5, 0.0), "lens": 28.0,
            "ground": -0.3, "ground_size": 34.0, "ground_centre": (0.0, 2.0), "flat": 6.5, "water": -40.0,
            "rocks": [((0.0, 4.0, 11.0), (16.0, 12.0, 5.0)), ((-10.0, 2.0, 8.0), (6.0, 9.0, 5.0)),
                      ((10.0, 3.0, 8.0), (6.0, 10.0, 5.0)), ((6.5, -0.6, -5.5), (2.5, 1.0, 2.0)),
                      ((-7.0, -0.7, -7.0), (2.0, 0.9, 2.0))],
            "lamp_power": 80.0, "sky": 0.7, "sky_rotation": 300.0, "exposure": -0.2,
        },
    },
}
