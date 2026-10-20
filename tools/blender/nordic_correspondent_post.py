"""The Mailman's post (docs/reference/nordic/round2/06_correspondent_jetty.jpg; inside, 07 as a shell only).

A slim, tall pavilion, 7 x 8 m and about 7 m high, on an eastern skerry by its jetty. Seen from the jetty as in
06: black timber down the left side (+X), a thick concrete pier at the front's left corner, then a narrow,
tall glass front (-Z) in black steel with its door slid open, the right side (-X) glazed towards the jetty and
the boat, a weathered-timber fascia and an oak soffit. Inside, one tall room (6.3 m) for the pigeonholes on the
back wall and the trays (furnished later). A small deck in front, at floor level, runs out to the -X side where
the jetty meets it.

Levels: floor 0, ceiling 6.3, roof top 6.75; the deck at -0.04.
"""
from __future__ import annotations

import math

from nordic_kit import Kit

CONCRETE = "nordic_concrete"
TIMBER = "nordic_timber_black"
OAK = "nordic_oak"
DECK = "nordic_deck"
STEEL = "nordic_steel_black"
ROOF = "nordic_roof"
LIGHT = "nordic_light_warm"

CEIL = 6.3
ROOF_TOP = 6.75
FOOT = -1.2
DECK_TOP = -0.04
TRANSOM = 2.7


def post_building(kit: Kit):
    s = "Shell"
    kit.box(s, (-3.56, -0.35, -4.06), (3.2, 0.0, 0.5), CONCRETE, sides={"top": OAK}, bevel=0.0)
    kit.box(s, (-3.2, -0.35, 0.5), (3.2, 0.0, 3.7), CONCRETE, sides={"top": OAK}, bevel=0.0)
    kit.box(s, (-3.3, FOOT, -3.8), (3.2, -0.35, 3.7), CONCRETE, bevel=0.0)

    # +X side: concrete, clad in black timber outside.
    kit.box(s, (3.2, FOOT, -3.7), (3.5, CEIL, 4.0), CONCRETE, bevel=0.02)
    kit.box(s, (3.5, -0.4, -3.7), (3.535, CEIL, 4.0), TIMBER, bevel=0.004, wall_run="v")
    kit.battens(s, "x", 3.535, 1, -3.7, 4.0, -0.4, CEIL)
    # The thick concrete pier at the front's +X corner.
    kit.box(s, (2.5, FOOT, -4.35), (3.55, CEIL, -3.7), CONCRETE, bevel=0.025)
    kit.ties(s, "z", -4.35, -1, 2.55, 3.5, -0.3, CEIL - 0.1, du=0.5)
    # Back wall (the pigeonhole wall inside).
    kit.box(s, (-3.5, FOOT, 3.7), (3.2, CEIL, 4.0), CONCRETE, bevel=0.02)
    kit.ties(s, "z", 4.0, 1, -3.4, 3.4, -0.3, CEIL - 0.1)
    kit.ties(s, "z", 3.7, -1, -3.4, 3.1, 0.1, CEIL - 0.1)
    # -X side: glass to the jetty for the front half, then concrete.
    kit.box(s, (-3.5, FOOT, 0.5), (-3.2, CEIL, 3.7), CONCRETE, bevel=0.02)
    kit.ties(s, "x", -3.5, -1, 0.6, 3.9, -0.3, CEIL - 0.1)
    kit.box("Frames", (-3.62, 0.0, -4.12), (-3.38, CEIL, -3.88), STEEL, bevel=0.006, segments=1)

    # The narrow glass front, its door slid open beside the pier, a transom at door height.
    door = (0.9, 2.42)
    kit.glazing("Glass", "Frames", "z", -4.0, -3.38, 2.5, 0.0, CEIL, mullions=(-0.4,), transoms=(TRANSOM,),
                openings=[door], jambs=False, frame_d=0.12)
    for a, b, y0, y1 in ((door[0] - 1.55, door[0] - 1.5, 0.0, TRANSOM - 0.05), (door[0] - 0.02, door[0] + 0.03, 0.0, TRANSOM - 0.05),
                         (door[0] - 1.55, door[0] + 0.03, 0.0, 0.07), (door[0] - 1.55, door[0] + 0.03, TRANSOM - 0.11, TRANSOM - 0.05)):
        kit.box("Frames", (a, y0, -4.115), (b, y1, -4.065), STEEL, bevel=0.004, segments=1)
    kit.quad("Glass", ((door[0] - 0.02, 0.07, -4.09), (door[0] - 1.5, 0.07, -4.09), (door[0] - 1.5, TRANSOM - 0.11, -4.09),
                       (door[0] - 0.02, TRANSOM - 0.11, -4.09)), "nordic_glass", uvs=((0, 0), (1, 0), (1, 1), (0, 1)))
    kit.glazing("Glass", "Frames", "x", -3.5, -3.88, 0.5, 0.0, CEIL, mullions=(-1.7,), transoms=(TRANSOM,),
                jambs=False)

    # Roof: a weathered timber fascia, oak soffit, 1.5 m over the front.
    kit.box(s, (-3.9, CEIL, -5.5), (3.9, ROOF_TOP, 4.3), DECK, sides={"top": ROOF, "bottom": OAK}, bevel=0.03,
            floor_run="x", wall_run="h")

    # The deck, out to the -X side where the jetty meets it.
    d = "Deck"
    x0, x1, z0, z1 = -6.0, 3.5, -7.2, -4.06
    kit.boards(d, x0, x1, z0, z1, DECK_TOP, along="x")
    kit.box(d, (x0, -0.32, z0 - 0.03), (x1, DECK_TOP - 0.032, z0), DECK, bevel=0.004, segments=1)
    kit.box(d, (x0 - 0.03, -0.32, z0 - 0.03), (x0, DECK_TOP - 0.032, z1), DECK, bevel=0.004, segments=1, floor_run="z")
    for x in (x0 + 0.3, -3.2, -0.4, 2.4):
        kit.box(d, (x - 0.06, FOOT - 1.0, z0 + 0.04), (x + 0.06, -0.32, z0 + 0.16), TIMBER, bevel=0.006, segments=1,
                wall_run="v")
    kit.marker("Marker_Jetty", (x0, DECK_TOP, (z0 + z1) / 2), math.pi / 2)
    kit.marker("Marker_Entrance", ((door[0] + door[1]) / 2, DECK_TOP, -4.8), math.pi)

    # Light.
    kit.box("Lights", (-3.1, CEIL - 0.02, 3.4), (3.0, CEIL, 3.46), LIGHT, bevel=0.0)
    kit.box("Lights", (-3.1, CEIL - 0.02, -3.7), (2.4, CEIL, -3.64), LIGHT, bevel=0.0)
    for i, (x, y, z) in enumerate(((0.0, 3.2, 0.5), (0.0, 5.6, 2.0))):
        kit.marker(f"Lamp_{i + 1}", (x, y, z), 0.0)

    # Colliders.
    kit.collide((-3.5, -0.35, -4.06), (3.2, 0.0, 3.7))
    kit.collide((3.2, 0.0, -3.7), (3.55, CEIL, 4.0))
    kit.collide((2.5, 0.0, -4.35), (3.55, CEIL, -3.7))
    kit.collide((-3.5, 0.0, 3.7), (3.2, CEIL, 4.0))
    kit.collide((-3.5, 0.0, 0.5), (-3.2, CEIL, 3.7))
    kit.collide((-3.56, 0.0, -4.06), (-3.44, CEIL, 0.5))
    kit.collide((-3.5, 0.0, -4.06), (door[0], CEIL, -3.94))
    kit.collide((door[1], 0.0, -4.06), (2.5, CEIL, -3.94))
    kit.collide((door[0], TRANSOM, -4.06), (door[1], CEIL, -3.94))
    kit.collide((x0, DECK_TOP - 0.2, z0), (x1, DECK_TOP, z1))


MODELS = {
    "correspondent_post": {
        "build": post_building,
        "preview": {
            # 06_correspondent_jetty.jpg: from out on the deck, the timber side on the left, the glass front.
            "camera": (5.6, 1.6, -14.0), "target": (-2.2, 2.7, -2.5), "lens": 26.0,
            "ground": -0.5, "ground_size": 34.0, "ground_centre": (2.0, 2.0), "flat": 6.0, "water": -1.2,
            "rocks": [((7.0, -0.7, -4.0), (3.0, 1.4, 4.0)), ((8.5, -0.9, -9.5), (2.4, 1.2, 2.4)),
                      ((-9.0, -1.1, 6.0), (4.0, 1.4, 4.0)), ((9.0, -0.6, 6.0), (4.0, 2.4, 5.0))],
            "lamp_power": 90.0, "sky": 0.7, "sky_rotation": 200.0, "exposure": -0.2,
        },
    },
}
