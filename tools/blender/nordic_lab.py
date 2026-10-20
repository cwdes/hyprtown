"""The Project Lab: the Lab lead's analysis room, on the main island's north plot (DECISIONS 148).

9.1 x 7 m and 3.95 m high, set level in the clearing where the north footpath ends. Its glass front (-Z) faces back
down the path toward the lodge, its door where the path arrives; the +X side (west) is one wall of glass too, so the evening light
rakes along the room. The back (+Z) is one long wall of board-formed concrete, bare inside: the corkboard (the pin
board) is hung on it at runtime. The -X side is concrete, clad in black timber outside, for the screens inside. A flat
roof oversails the glass, and over the back wall a long north-light slot of glass lets daylight wash down the board,
the one thing that says from outside that a wall in here is the point. A timber deck before the door lies on the
levelled rock where the path ends. Furnished at runtime (scripts/nordic/interiors/lab.gd): the board, the screens, a
long steel-and-oak desk with a lamp raking across the board.

Levels: floor 0, ceiling 3.5, roof top 3.95; the deck at -0.04.
"""
from __future__ import annotations

from nordic_kit import Kit

CONCRETE = "nordic_concrete"
TIMBER = "nordic_timber_black"
OAK = "nordic_oak"
DECK = "nordic_deck"
ROOF = "nordic_roof"
LIGHT = "nordic_light_warm"

CEIL = 3.5
ROOF_TOP = 3.95
FOOT = -1.2
DECK_TOP = -0.04
TRANSOM = 2.6
X0, X1 = -4.55, 4.55  # outside faces of the side walls
XI0 = -4.25  # the -X wall's inside face (the +X side is glass, at X1 - 0.15)
XG = 4.4  # the +X glass wall's plane
Z0, Z1 = -3.5, 3.5  # the front glass's plane; the back wall's outside face
ZI1 = 3.2  # the back wall's inside face
DOOR = (-2.0, -1.0)  # where the path arrives
SLOT = (2.55, 3.2)  # the north-light slot in the roof over the back wall (z)


def lab_building(kit: Kit):
    s = "Shell"
    # The floor: concrete under an oak top, down into the rock.
    kit.box(s, (X0, -0.35, Z0), (X1, 0.0, Z1), CONCRETE, sides={"top": OAK}, bevel=0.0)
    kit.box(s, (X0, FOOT, Z0 + 0.1), (X1, -0.35, Z1 - 0.1), CONCRETE, bevel=0.0)

    # The back wall (+Z): one long run of board-formed concrete, bare inside for the board.
    kit.box(s, (X0, FOOT, ZI1), (X1, CEIL, Z1), CONCRETE, bevel=0.02)
    kit.ties(s, "z", Z1, 1, X0 + 0.1, X1 - 0.1, -0.3, CEIL - 0.1)
    # -X: concrete, black timber outside.
    kit.box(s, (X0, FOOT, Z0 - 0.15), (XI0, CEIL, ZI1), CONCRETE, bevel=0.02)
    kit.box(s, (X0 - 0.035, -0.4, Z0 - 0.15), (X0, CEIL, Z1), TIMBER, bevel=0.004, wall_run="v")
    kit.battens(s, "x", X0 - 0.035, -1, Z0 - 0.15, Z1, -0.4, CEIL)
    kit.ties(s, "x", XI0, 1, Z0 + 0.1, ZI1 - 0.1, 0.1, CEIL - 0.1)

    # The front glass (-Z) toward the path, its door where the path arrives; the +X side glass floor to ceiling.
    kit.glazing("Glass", "Frames", "z", Z0, XI0, XG, 0.0, CEIL, mullions=(-3.1, 0.4, 2.4), transoms=(TRANSOM,),
                openings=[DOOR], frame_d=0.12)
    kit.glazing("Glass", "Frames", "x", XG, Z0, ZI1, 0.0, CEIL, mullions=(-1.2, 1.0), transoms=(TRANSOM,),
                frame_d=0.12)

    # The roof: weathered timber over an oak soffit, oversailing the glass; the north-light slot over the back wall.
    kit.box(s, (X0 - 0.35, CEIL, Z0 - 1.3), (X1 + 0.6, ROOF_TOP, SLOT[0]), DECK, sides={"top": ROOF, "bottom": OAK},
            bevel=0.03, floor_run="x", wall_run="h")
    kit.box(s, (X0 - 0.35, CEIL, SLOT[1]), (X1 + 0.6, ROOF_TOP, Z1 + 0.25), DECK, sides={"top": ROOF, "bottom": OAK},
            bevel=0.03, floor_run="x", wall_run="h")
    # The slot's upstand: concrete, its glass sloping up toward the back so the light falls down the wall.
    kit.box(s, (X0 - 0.35, ROOF_TOP, SLOT[0] - 0.12), (X1 + 0.6, ROOF_TOP + 0.55, SLOT[0]), CONCRETE, bevel=0.01)
    kit.quad("Glass", [(X0 - 0.35, ROOF_TOP + 0.55, SLOT[0]), (X0 - 0.35, ROOF_TOP, SLOT[1]),
                       (X1 + 0.6, ROOF_TOP, SLOT[1]), (X1 + 0.6, ROOF_TOP + 0.55, SLOT[0])], "nordic_glass")

    # The deck before the door, on the levelled rock where the path ends, a concrete kerb under its outer edge.
    d = "Deck"
    z0, z1 = -5.2, Z0 - 0.06
    kit.boards(d, X0, X1, z0, z1, DECK_TOP, along="x")
    kit.box(d, (X0, -0.36, z0 - 0.04), (X1, DECK_TOP - 0.032, z0), CONCRETE, bevel=0.01, segments=1)
    kit.marker("Marker_Entrance", ((DOOR[0] + DOOR[1]) / 2, DECK_TOP, -4.1), 3.14159265)
    kit.marker("Marker_Board", (0.0, 0.0, ZI1), 0.0)

    # Light strips along the glass heads, inside; the pendants' markers over the desk and the room's front.
    kit.box("Lights", (XI0 + 0.1, CEIL - 0.02, Z0 + 0.22), (XG - 0.2, CEIL, Z0 + 0.28), LIGHT, bevel=0.0)
    for i, (x, y, z) in enumerate(((-1.6, 2.9, -1.2), (1.6, 2.9, -1.2))):
        kit.marker(f"Lamp_{i + 1}", (x, y, z), 0.0)

    # Colliders: the floor, the walls, the glass (the doorway open), the deck.
    kit.collide((X0, -0.35, Z0), (X1, 0.0, Z1))
    kit.collide((X0, 0.0, ZI1), (X1, CEIL, Z1))
    kit.collide((X0, 0.0, Z0 - 0.15), (XI0, CEIL, ZI1))
    kit.collide((XG - 0.06, 0.0, Z0), (XG + 0.06, CEIL, ZI1))
    kit.collide((XI0, 0.0, Z0 - 0.06), (DOOR[0], CEIL, Z0 + 0.06))
    kit.collide((DOOR[1], 0.0, Z0 - 0.06), (XG, CEIL, Z0 + 0.06))
    kit.collide((DOOR[0], TRANSOM, Z0 - 0.06), (DOOR[1], CEIL, Z0 + 0.06))
    kit.collide((X0, DECK_TOP - 0.2, z0), (X1, DECK_TOP, z1 + 0.06))


MODELS = {
    "lab": {
        "build": lab_building,
        "preview": {
            # From the end of the path: the front glass and the door, the glass side on the right.
            "camera": (6.5, 1.6, -13.5), "target": (-0.5, 1.8, 0.0), "lens": 28.0,
            "ground": -0.06, "ground_size": 36.0, "ground_centre": (0.0, 0.0), "flat": 9.5, "water": -5.0,
            "rocks": [((-8.5, -0.6, 4.0), (3.0, 1.2, 3.0)), ((8.0, -0.7, 5.0), (2.6, 1.2, 2.6))],
            "lamp_power": 90.0, "sky": 0.7, "sky_rotation": 200.0, "exposure": -0.2,
        },
    },
}
