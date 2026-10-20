"""The Workshop: the room where the owner runs
their own Claude Code session, each subagent the session starts working at a bench. On the main island's south-west
plot (Layout.PLOTS[2]), level with the rock where the south-west path ends.

A long, low hall under a sawtooth roof of north lights, the even light of a joiner's shop. The roof is three teeth
across the hall, each rising toward the north to a strip of glass that runs the hall's whole length, so the ridges
run east to west, down the hall, and both gables carry the saw's profile. The east gable, toward the path, is all
glass, set back in a deep concrete frame (the side walls and the teeth run on past it), so from the path you look
straight down the hall. The west gable is solid board-formed concrete: the back wall of the foreman's end, where
the owner's desk stands on a low concrete dais (three risers) and faces back down the hall toward the door. Three
benches line each side wall (scripts/nordic/interiors/claude_code.gd furnishes them, the desk, its screen, the board
of sessions inside the door and the lamp over it).

Frame: -Z is the front (east, the path), +X south, -X north (the north lights face -X). Levels: floor 0 (black-stained boards), the
dais 0.45 (a plinth of polished concrete), the soffits from 2.75 (a valley) to 3.8 (a ridge), the deck at -0.04; the
walls go down to -4.6 as one board-formed mass, so the west end stands on its own concrete over the slope.
"""
from __future__ import annotations

from nordic_kit import Kit

CONCRETE = "nordic_concrete"
FLOOR = "nordic_concrete_floor"
OAK = "nordic_oak"
DECK = "nordic_deck"
ROOF = "nordic_roof"
DARK = "nordic_timber_black"
STEEL = "nordic_steel_black"

FOOT = -4.6  # the walls and the slab go down as one board-formed mass: the west end stands over the knoll's fall
DECK_TOP = -0.04
X0, X1 = -3.7, 3.7  # outside faces of the side walls (0.4 m thick: the frame's piers, and no damp through them)
XI0, XI1 = -3.3, 3.3  # their inside faces
Z_GLASS = -3.9  # the east gable's glass, set back in the frame
Z_FRAME = -4.9  # the frame's face: the side walls and the teeth run on past the glass to here
ZI1, Z1 = 5.2, 5.6  # the west wall's inside and outside faces
DECK_FRONT = -5.5  # where the path meets the deck
# The teeth, north to south: (a, b) with the ridge (high, glazed) at a and the valley (low) at b.
TEETH = tuple((X0 + (X1 - X0) * k / 3, X0 + (X1 - X0) * (k + 1) / 3) for k in range(3))
LOW, HIGH = 2.75, 3.8  # the soffit at a valley and at a ridge
SLAB = 0.28  # the teeth's depth, measured upright: their edges are the frame's concrete  # the teeth's depth, measured upright
ROOF_END = Z1 + 0.25  # the teeth oversail the west wall a little
DOOR = (-0.6, 0.6)
TRANSOM = 2.4
# The gable's mullions: at the valleys only (with the door's jambs), so each tooth is one bay of glass.
MULLIONS = (TEETH[1][0], TEETH[2][0])
# The dais at the west end: its front edge, its height in RISERS equal risers, TREAD deep.
DAIS = 0.45
DAIS_FRONT = 3.1
RISERS = 3
TREAD = 0.32


def soffit(x: float) -> float:
    """The ceiling's height over x (inside): each tooth's soffit rises from its valley (b) to its ridge (a)."""
    for a, b in TEETH:
        if a <= x <= b:
            return LOW + (b - x) / (b - a) * (HIGH - LOW)
    return LOW


def face(kit: Kit, part, points, material, toward, floor_run="x", wall_run="h"):
    """One flat face through `points`, wound so it faces `toward` (a direction)."""
    a, b, c = points[0], points[1], points[2]
    u = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    v = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    if n[0] * toward[0] + n[1] * toward[1] + n[2] * toward[2] < 0:
        points = list(reversed(points))
    kit.quad(part, points, material, floor_run=floor_run, wall_run=wall_run)


def tooth(kit: Kit, part, a: float, b: float, z0: float, z1: float):
    """One tooth of the roof from z0 to z1: an oak soffit sloping up from the valley (b) to the ridge (a), a dark roof
    over it, its edges and ends board-formed concrete, upright (so the gables' saw reads as the frame's crisp head)."""
    rise, run = HIGH - LOW, b - a
    face(kit, part, [(b, LOW, z0), (a, HIGH, z0), (a, HIGH, z1), (b, LOW, z1)], OAK, (-rise, -run, 0.0), floor_run="z")
    face(kit, part, [(b, LOW + SLAB, z0), (a, HIGH + SLAB, z0), (a, HIGH + SLAB, z1), (b, LOW + SLAB, z1)], ROOF,
         (rise, run, 0.0), floor_run="z")
    face(kit, part, [(b, LOW, z0), (b, LOW + SLAB, z0), (b, LOW + SLAB, z1), (b, LOW, z1)], CONCRETE, (1.0, 0.0, 0.0))
    face(kit, part, [(a, HIGH, z0), (a, HIGH + SLAB, z0), (a, HIGH + SLAB, z1), (a, HIGH, z1)], CONCRETE, (-1.0, 0.0, 0.0))
    for z, out in ((z0, -1.0), (z1, 1.0)):
        face(kit, part, [(b, LOW, z), (a, HIGH, z), (a, HIGH + SLAB, z), (b, LOW + SLAB, z)], CONCRETE, (0.0, 0.0, out))


def gable_glass(kit: Kit):
    """The east gable: glass between the side walls up to the teeth's soffits, in a black steel frame (a sill, the
    mullions, a transom at the door's head, a head along each tooth's slope), the door in the middle tooth."""
    z = Z_GLASS
    depth = 0.1
    edges = sorted(set([XI0] + list(MULLIONS) + [DOOR[0], DOOR[1], XI1]))
    for u0, u1 in zip(edges, edges[1:]):
        door = DOOR[0] <= (u0 + u1) / 2 <= DOOR[1]
        a0, a1 = u0 + 0.025, u1 - 0.025
        if not door:
            face(kit, "Glass", [(a0, 0.05, z), (a1, 0.05, z), (a1, TRANSOM - 0.025, z), (a0, TRANSOM - 0.025, z)],
                 "nordic_glass", (0, 0, -1))
        # Over the transom, each pane's head follows its tooth's slope.
        t0, t1 = soffit_at(a0, u0, u1) - 0.05, soffit_at(a1, u0, u1) - 0.05
        face(kit, "Glass", [(a0, TRANSOM + 0.025, z), (a1, TRANSOM + 0.025, z), (a1, t1, z), (a0, t0, z)],
             "nordic_glass", (0, 0, -1))
    # The frame: the sill (not across the door), the transom, the mullions and jambs up to the soffit, the heads.
    for u0, u1 in ((XI0, DOOR[0]), (DOOR[1], XI1)):
        kit.box("Frames", (u0, 0.0, z - depth / 2), (u1, 0.05, z + depth / 2), STEEL, bevel=0.004, segments=1)
    kit.box("Frames", (XI0, TRANSOM - 0.025, z - depth / 2), (XI1, TRANSOM + 0.025, z + depth / 2), STEEL,
            bevel=0.004, segments=1)
    for u in [XI0 + 0.025] + list(MULLIONS) + [DOOR[0] - 0.025, DOOR[1] + 0.025, XI1 - 0.025]:
        top = max(soffit(u - 0.03), soffit(u + 0.03))
        kit.box("Frames", (u - 0.025, 0.0, z - depth / 2), (u + 0.025, top, z + depth / 2), STEEL, bevel=0.004,
                segments=1)
    for a, b in TEETH:
        x_lo, x_hi = min(b, XI1), max(a, XI0)
        y_lo = LOW + (b - x_lo) / (b - a) * (HIGH - LOW) - 0.025
        y_hi = LOW + (b - x_hi) / (b - a) * (HIGH - LOW) - 0.025
        kit.beam("Frames", (x_lo, y_lo, z), (x_hi, y_hi, z), depth, 0.05, STEEL, up=(0.0, 1.0, 0.0))


def soffit_at(x: float, u0: float, u1: float) -> float:
    """The soffit over x, taken from the tooth the pane between u0 and u1 lies under (a pane never spans a valley)."""
    mid = (u0 + u1) / 2
    for a, b in TEETH:
        if a <= mid <= b:
            return LOW + (b - x) / (b - a) * (HIGH - LOW)
    return LOW


def north_lights(kit: Kit):
    """Each tooth's glass, upright at its ridge, facing north, the hall's whole length (and on over the porch, so the
    strip reads unbroken from the path): the north wall's clerestory and the two valleys' strips."""
    for a, _b in TEETH:
        c = (X0 + XI0) / 2 if a == TEETH[0][0] else a
        mullions = [Z_GLASS + 1.25 * k for k in range(10) if Z_GLASS + 1.25 * k < ZI1 - 0.4]
        kit.glazing("Glass", "Frames", "x", c, Z_FRAME, ZI1, LOW + SLAB, HIGH, mullions=mullions, frame_w=0.05,
                    frame_d=0.08, sill=0.04, head=0.04)


def workshop(kit: Kit):
    s = "Shell"
    # The floor: black-stained boards down the hall's length (Juvet's dark floors: the light falls on the benches).
    kit.box(s, (X0, -0.35, Z_GLASS), (X1, 0.0, Z1), CONCRETE, sides={"top": DARK}, bevel=0.0, floor_run="z")
    kit.box(s, (X0, FOOT, Z_GLASS + 0.1), (X1, -0.35, Z1 - 0.1), CONCRETE, bevel=0.0)

    # The side walls, board-formed concrete, running on past the glass to the frame's face: the north one to the
    # clerestory's sill, the south one to the valley under the southern tooth.
    # Both blank: the benches face the wall, under their pegboards (a window over each north bench was tried: from
    # the west boardwalk it broke the long wall into three dark holes, and inside it put the outdoors behind the
    # benches the owner looks along).
    kit.box(s, (X0, FOOT, Z_FRAME), (XI0, LOW + SLAB, Z1), CONCRETE, bevel=0.025)
    kit.box(s, (XI1, FOOT, Z_FRAME), (X1, soffit(XI1), Z1), CONCRETE, bevel=0.025)
    kit.ties(s, "x", XI0, 1, Z_GLASS + 0.2, ZI1 - 0.2, 0.15, LOW - 0.1)
    kit.ties(s, "x", XI1, -1, Z_GLASS + 0.2, ZI1 - 0.2, 0.15, LOW - 0.15)
    kit.ties(s, "x", X0, -1, Z_FRAME + 0.2, Z1 - 0.2, -0.3, LOW)
    kit.ties(s, "x", X1, 1, Z_FRAME + 0.2, Z1 - 0.2, -0.3, LOW - 0.2)

    # The west wall: solid, its top the saw of the soffits (the teeth sit on it and oversail it).
    outline = [(X0, FOOT), (X1, FOOT), (X1, LOW)]
    for a, b in reversed(TEETH):
        outline.append((a, HIGH) if a > X0 else (X0, HIGH))
        if a > X0:
            outline.append((a, LOW))
    kit.prism(s, outline, "z", ZI1, Z1, CONCRETE, bevel=0.0)
    kit.ties(s, "z", ZI1, -1, XI0 + 0.3, XI1 - 0.3, DAIS + 0.2, LOW - 0.1)
    kit.ties(s, "z", Z1, 1, X0 + 0.3, X1 - 0.3, -0.4, LOW - 0.1)

    # The roof: three teeth from the frame's face to past the west wall.
    for a, b in TEETH:
        tooth(kit, s, a, b, Z_FRAME, ROOF_END)
    # The valleys' black steel beams, the hall's length, carrying the teeth's low ends and the glass over them.
    for a, b in TEETH[:-1]:
        kit.box(s, (b - 0.09, LOW - 0.36, Z_GLASS - 0.05), (b + 0.09, LOW, ROOF_END - 0.1), STEEL, bevel=0.006, segments=1)

    north_lights(kit)
    gable_glass(kit)

    # The dais at the west end: a plinth of polished concrete, three risers up from the oak floor, the full width.
    kit.box(s, (XI0, -0.05, DAIS_FRONT), (XI1, DAIS, ZI1), FLOOR, bevel=0.012, floor_run="x")
    kit.steps(s, "z", -1, XI0, XI1, DAIS_FRONT, DAIS, 0.0, RISERS, TREAD, FLOOR, bevel=0.01, base=0.05)

    # The deck before the door, on the levelled rock where the path ends, a concrete kerb under its outer edge; it
    # runs on into the frame to the glass.
    d = "Deck"
    kit.boards(d, X0, X1, DECK_FRONT, Z_FRAME, DECK_TOP, along="x")
    kit.boards(d, XI0, XI1, Z_FRAME, Z_GLASS - 0.06, DECK_TOP, along="x")
    # Under it the building's base: board-formed concrete down with the walls, so where the knoll falls away to the
    # north the deck stands on the plinth, never over a void.
    kit.box(s, (X0, FOOT, DECK_FRONT - 0.04), (X1, DECK_TOP - 0.032, Z_FRAME), CONCRETE, bevel=0.01, segments=1)
    kit.box(s, (XI0, FOOT, Z_FRAME), (XI1, DECK_TOP - 0.032, Z_GLASS), CONCRETE, bevel=0.0, segments=1)

    kit.marker("Marker_Entrance", ((DOOR[0] + DOOR[1]) / 2, DECK_TOP, Z_GLASS - 0.5), 3.14159265)
    # The foreman's desk on the dais, its middle (the screen on it faces the chair, +Z; the desk faces the door).
    kit.marker("Marker_Desk", (0.0, DAIS, 3.7), 0.0)
    # The room's own soft fill (buildings.gd hangs a warm light at each; the room's script sets them): down the hall's
    # middle under the central tooth, and on the dais beside the desk (lowered there, it pools on the oak, clear of the
    # screen).
    for i, (x, y, z) in enumerate(((0.0, 2.55, -2.0), (0.0, 2.55, 1.2), (2.2, 2.9, 4.4))):
        kit.marker(f"Lamp_{i + 1}", (x, y, z), 0.0)

    # Colliders: the floor, the walls (the north one up over the clerestory), the gable's glass with the doorway open,
    # the dais (its steps' ramp is the kit's), the deck.
    # (The floor's collider only inside the walls: what stands outside a wall finds the rock there, not the floor.)
    kit.collide((XI0, -0.35, Z_GLASS), (XI1, 0.0, ZI1))
    kit.collide((X0, 0.0, Z_FRAME), (XI0, HIGH, Z1))
    kit.collide((XI1, 0.0, Z_FRAME), (X1, LOW + 0.3, Z1))
    kit.collide((X0, 0.0, ZI1), (X1, HIGH, Z1))
    kit.collide((XI0, 0.0, Z_GLASS - 0.06), (DOOR[0], HIGH, Z_GLASS + 0.06))
    kit.collide((DOOR[1], 0.0, Z_GLASS - 0.06), (XI1, HIGH, Z_GLASS + 0.06))
    kit.collide((DOOR[0], TRANSOM, Z_GLASS - 0.06), (DOOR[1], HIGH, Z_GLASS + 0.06))
    kit.collide((XI0, 0.0, DAIS_FRONT), (XI1, DAIS, ZI1))
    kit.collide((X0, DECK_TOP - 0.2, DECK_FRONT), (X1, DECK_TOP, Z_GLASS + 0.06))


MODELS = {
    "claude_code": {
        "build": workshop,
        "preview": {
            # From the path: the glass gable in its frame, the hall beyond, the saw against the sky.
            "camera": (5.5, 1.6, -16.0), "target": (0.0, 2.0, 0.0), "lens": 28.0,
            "ground": -0.06, "ground_size": 40.0, "ground_centre": (0.0, 0.0), "flat": 12.0, "water": -5.0,
            "rocks": [((-9.0, -0.6, 4.0), (3.0, 1.2, 3.0)), ((8.5, -0.7, 5.0), (2.6, 1.2, 2.6))],
            "lamp_power": 60.0, "sky": 0.7, "sky_rotation": 200.0, "exposure": -0.2,
        },
    },
}
