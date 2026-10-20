"""Paths: the boardwalk pieces (ART_DIRECTION: plain, continuous boardwalks, all alike).

boardwalk_segment  4 m straight, 2.6 m wide (two people side by side), deck top at y = 0, running along Z; tiles
                   end to end (z = +-2), its boards, fascia and stringers running on from one segment into the next.
                   Built as Nordic park boardwalks are, light at the edge: the boards' ends over a slim fascia (about
                   9 cm of edge in all), the stringers that carry them set well back under the deck in its shadow
                   (SET_BACK), the posts under the outer stringers.
boardwalk_corner   a 2.6 m square turning 90 degrees: open on its +Z edge (boards across, like a segment along Z)
                   and its +X edge (like a segment along X), mitred on the diagonal. Rotate it for other turns.
boardwalk_landing  4.4 x 4.4 m, open on all four edges, rim joists all round: wide enough that a segment leaving
                   it at up to about 30 degrees off square still lands on it.
No rails on the boardwalks (the references have none) and no lanterns: warm points of light are kept for the
windows and the amber `ask` lamps (ART_DIRECTION, tonal hierarchy). The stair up the fjord's cliff is cut into
the rock face by the world itself (scripts/nordic/cliff.gd and fjord.gd), not a module.
"""
from __future__ import annotations

import math

from nordic_kit import Kit

DECK = "nordic_deck"
POST = "nordic_timber_black"

WIDTH = 2.6
HALF = WIDTH / 2
BOARD_T = 0.032
JOIST_Y = (-0.232, -BOARD_T)
JOISTS = (-1.215, -0.405, 0.405, 1.215)  # the corner's and landing's joists, about 0.8 m apart
POST_X = 1.15  # the corner's and landing's posts
LANDING_HALF = 2.2
POST_BOTTOM = -3.0
# The segment: its outer stringers this far in from the deck's edge (the boards reach out over them), so the deck
# shows a slim edge, the boards' ends over a fascia, and the frame under it stays in shadow
# (scripts/nordic/joints.gd's SET_BACK matches it).
SET_BACK = 0.32
STRINGERS = (-(HALF - SET_BACK), -0.33, 0.33, HALF - SET_BACK)
STRINGER_W = 0.07
# The fascia under the boards' ends: a slim board, a centimetre in from their ends.
FASCIA_T = 0.022
FASCIA_H = 0.06
FASCIA_IN = 0.01
# The bearer (on its pair of posts) under the stringers, short of the fascia.
BEARER_Y = (-0.37, JOIST_Y[0])


def joist_z(kit, x, z0, z1, material=DECK):
    kit.box("Boardwalk", (x - 0.035, JOIST_Y[0], z0), (x + 0.035, JOIST_Y[1], z1), material, bevel=0.006, segments=1,
            floor_run="z", wall_run="h")


def joist_x(kit, z, x0, x1):
    kit.box("Boardwalk", (x0, JOIST_Y[0], z - 0.035), (x1, JOIST_Y[1], z + 0.035), DECK, bevel=0.006, segments=1,
            floor_run="x", wall_run="h")


def timber_post(kit, x, z, top=JOIST_Y[0]):
    kit.box("Boardwalk", (x - 0.06, POST_BOTTOM, z - 0.06), (x + 0.06, top, z + 0.06), POST, bevel=0.008,
            segments=1, wall_run="v")


def boardwalk_segment(kit: Kit):
    # Boards across the way, flush with the segment's ends (a hairline gap where two segments meet, as between any
    # two boards), so tiled segments read as one deck.
    kit.boards("Boardwalk", -HALF, HALF, -2.0, 2.0, 0.0, along="x", lengths=(WIDTH, WIDTH), stagger=False)
    # The stringers, dark and set back under the deck; they butt end to end with the next segment's.
    for x in STRINGERS:
        joist_z(kit, x, -2.0, 2.0, POST)
    # The fascia: a slim board under the boards' ends, carried on blocks from the outer stringers every metre.
    for sign in (-1.0, 1.0):
        outer = sign * (HALF - FASCIA_IN)
        inner = outer - sign * FASCIA_T
        kit.box("Boardwalk", (min(outer, inner), -BOARD_T - FASCIA_H, -2.0), (max(outer, inner), -BOARD_T, 2.0), DECK,
                bevel=0.004, segments=1, floor_run="z", wall_run="h")
        stringer = sign * (HALF - SET_BACK + STRINGER_W / 2)
        for z in (-1.5, -0.5, 0.5, 1.5):
            kit.box("Boardwalk", (min(stringer, inner), -BOARD_T - FASCIA_H + 0.01, z - 0.03),
                    (max(stringer, inner), -BOARD_T, z + 0.03), POST, bevel=0.0, segments=1)
    # One bent at mid-length (a bearer on two posts under the outer stringers), so tiled segments carry a bent every
    # 4 m; the bearer stops short of the fascia, in the shadow.
    reach = HALF - SET_BACK + 0.1
    kit.box("Boardwalk", (-reach, BEARER_Y[0], -0.06), (reach, BEARER_Y[1], 0.06), POST, bevel=0.008, segments=1)
    for x in (STRINGERS[0], STRINGERS[-1]):
        timber_post(kit, x, 0.0, top=BEARER_Y[0])
    kit.collide((-HALF, -0.12, -2.0), (HALF, 0.0, 2.0))
    kit.marker("End_A", (0, 0, -2.0), 0.0)
    kit.marker("End_B", (0, 0, 2.0), math.pi)


def boardwalk_corner(kit: Kit):
    pitch = 0.148
    gap = 0.008
    rows = int(round(WIDTH / pitch))
    pitch = WIDTH / rows
    for r in range(rows):
        # Half A (next to the +Z edge): boards along X, ending on the mitre x = z.
        c0 = HALF - (r + 1) * pitch + gap / 2
        c1 = HALF - r * pitch - gap / 2
        if c0 - gap + HALF > 0.05:
            outline = [(-HALF, c0), (c0 - gap, c0), (c1 - gap, c1), (-HALF, c1)]
            kit.prism("Boardwalk", outline, "y", -BOARD_T, 0.0, DECK, floor_run="x",
                      plank=kit.board_plank((c0 + c1) / 2, c1 - c0))
        # Half B (next to the +X edge): boards along Z, ending on the mitre.
        if c0 - gap + HALF > 0.05:
            outline = [(c0, -HALF), (c1, -HALF), (c1, c1 - gap), (c0, c0 - gap)]
            kit.prism("Boardwalk", outline, "y", -BOARD_T, 0.0, DECK, floor_run="z",
                      plank=kit.board_plank((c0 + c1) / 2, c1 - c0))
    for x in JOISTS:
        joist_z(kit, x, -HALF, HALF)
    for z in (JOISTS[0], JOISTS[-1]):
        joist_x(kit, z, -HALF, HALF)
    for x in (-POST_X, POST_X):
        for z in (-POST_X, POST_X):
            timber_post(kit, x, z)
    kit.collide((-HALF, -0.12, -HALF), (HALF, 0.0, HALF))
    kit.marker("End_A", (0, 0, HALF), math.pi)
    kit.marker("End_B", (HALF, 0, 0), -math.pi / 2)


def boardwalk_landing(kit: Kit):
    half = LANDING_HALF
    rim = half - 0.035
    kit.boards("Boardwalk", -half, half, -half, half, 0.0, along="x", lengths=(2 * half, 2 * half), stagger=False)
    # The segments' joists carry straight on across it, with a rim joist at each edge and one down the middle.
    for x in (-rim, *JOISTS, rim):
        joist_z(kit, x, -half, half)
    for z in (-rim, 0.0, rim):
        joist_x(kit, z, -half + 0.07, half - 0.07)
    for x in (-half + 0.15, half - 0.15):
        for z in (-1.8, -0.6, 0.6, 1.8):
            timber_post(kit, x, z)
    kit.collide((-half, -0.12, -half), (half, 0.0, half))
    kit.marker("End_N", (0, 0, -half), 0.0)
    kit.marker("End_S", (0, 0, half), math.pi)
    kit.marker("End_E", (half, 0, 0), -math.pi / 2)
    kit.marker("End_W", (-half, 0, 0), math.pi / 2)


MODELS = {
    "boardwalk_segment": {"build": boardwalk_segment, "sheet": {"offset": (-10.0, 0.0, -7.0)}},
    "boardwalk_corner": {"build": boardwalk_corner, "sheet": {"offset": (-10.0, 0.0, -10.3)}},
    "boardwalk_landing": {"build": boardwalk_landing, "sheet": {"offset": (-10.0, 0.0, -2.8)}},
}
