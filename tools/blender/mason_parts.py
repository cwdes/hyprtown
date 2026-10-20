"""The Mason's kit of parts for new buildings (DECISIONS 187): the concrete-and-glass pavilion family of the Lab and
the office, as modules a building script under tools/blender/mason/ puts together.

The owner's, like nordic_kit.py under it: the Mason can read it but not change it (sidecar workspace.py), so nothing a
task wrote is ever imported by the owner's own tools/blender/build.sh. docs/MASON_BUILDINGS.md is the guide.

Everything is in Godot's coordinates, as in nordic_kit.py: metres, Y up, the front (the glass and the main entrance)
facing -Z, the origin at the centre of the footprint at floor level (the floor's top is y = 0).

    from nordic_kit import Kit
    import mason_parts as parts

    def chamber(kit: Kit):
        p = parts.Pavilion(width=8.0, depth=6.5, door=(-0.65, 0.65))
        p.floor(kit)
        p.back_wall(kit)                        # +Z: board-formed concrete, bare inside
        p.side_wall(kit, -1, clad=True)         # -X: concrete, black timber battens outside
        p.glass_side(kit, +1)                   # +X: glass floor to ceiling
        p.front_glass(kit, mullions=(-2.6, 2.6))
        p.roof(kit, slot=True)                  # flat roof oversailing the glass, a north-light slot over the back
        p.deck(kit)                             # timber deck before the door, Marker_Entrance on it
        p.light_strip(kit)
        p.lamps(kit, [(-1.5, -1.0), (1.5, -1.0)])
        p.colliders(kit)                        # floor, walls, glass with the doorway open, the deck

    MODELS = {"philosophy_chamber": {"build": chamber, "preview": parts.preview(8.0, 6.5)}}

Materials (assets/nordic/materials/materials.json; only these names exist in the world): nordic_concrete,
nordic_concrete_floor, nordic_timber_black, nordic_oak, nordic_deck, nordic_roof, nordic_glass, nordic_steel_black,
nordic_light_warm, nordic_tie. Nodes the world expects: Shell, Glass, Frames, Deck, Lights, Collision-colonly,
Marker_Entrance (on the deck, facing out), Lamp_<n> (where warm lights hang inside).
"""
from __future__ import annotations

from nordic_kit import Kit

CONCRETE = "nordic_concrete"
FLOOR = "nordic_concrete_floor"
TIMBER = "nordic_timber_black"
OAK = "nordic_oak"
DECK = "nordic_deck"
ROOF = "nordic_roof"
GLASS = "nordic_glass"
LIGHT = "nordic_light_warm"
MATERIALS = (CONCRETE, FLOOR, TIMBER, OAK, DECK, ROOF, GLASS, "nordic_steel_black", LIGHT, "nordic_tie")

# The family's measures (the Lab, the office): a 3.5 m ceiling under a 0.45 m roof, walls 0.3 m of
# concrete going 1.2 m down into the rock, glass in black steel with a transom at 2.6 m, a deck 1.7 m deep before the
# front at -0.04, the roof oversailing the front glass by 1.3 m.
CEIL = 3.5
ROOF_DEPTH = 0.45
FOOT = -1.2
WALL = 0.3
TRANSOM = 2.6
DECK_TOP = -0.04
DECK_DEPTH = 1.7
OVERSAIL = 1.3
GLASS_INSET = 0.15  # a glass side's plane, in from the footprint's edge


class Pavilion:
    """One room: a rectangle `width` (x) by `depth` (z) of outside faces, its front glass at z = -depth/2 with a door
    `door` = (x0, x1) in it (at least 1.27 m clear). Each method adds one module; colliders() adds the colliders for the
    modules added so far."""

    def __init__(self, width: float, depth: float, door=(-0.65, 0.65), ceil: float = CEIL):
        if width < 4.0 or depth < 4.0 or width > 24.0 or depth > 16.0:
            raise ValueError("a pavilion is 4 to 24 m wide and 4 to 16 m deep")
        if door[1] - door[0] < 1.27:
            raise ValueError("a doorway is at least 1.27 m clear")
        self.x0, self.x1 = -width / 2, width / 2
        self.z0, self.z1 = -depth / 2, depth / 2
        self.door = door
        self.ceil = ceil
        self.roof_top = ceil + ROOF_DEPTH
        self.walls: dict[str, str] = {}  # side -> "concrete" | "glass"
        self.has_deck = False
        self.slot: tuple[float, float] | None = None

    # ---- the planes the walls stand in ------------------------------------------------------------------------

    @property
    def inner_x0(self) -> float:
        return self.x0 + WALL if self.walls.get("-x") == "concrete" else self.x0 + GLASS_INSET

    @property
    def inner_x1(self) -> float:
        return self.x1 - WALL if self.walls.get("+x") == "concrete" else self.x1 - GLASS_INSET

    @property
    def inner_z1(self) -> float:
        return self.z1 - WALL

    # ---- modules ------------------------------------------------------------------------------------------------

    def floor(self, kit: Kit, top: str = OAK):
        """Concrete under an oak (or concrete floor) top, down into the rock."""
        kit.box("Shell", (self.x0, -0.35, self.z0), (self.x1, 0.0, self.z1), CONCRETE, sides={"top": top}, bevel=0.0)
        kit.box("Shell", (self.x0, FOOT, self.z0 + 0.1), (self.x1, -0.35, self.z1 - 0.1), CONCRETE, bevel=0.0)

    def back_wall(self, kit: Kit, ties: bool = True):
        """+Z: one run of board-formed concrete, bare inside (for a board, shelves or screens)."""
        kit.box("Shell", (self.x0, FOOT, self.inner_z1), (self.x1, self.ceil, self.z1), CONCRETE, bevel=0.02)
        if ties:
            kit.ties("Shell", "z", self.z1, 1, self.x0 + 0.1, self.x1 - 0.1, -0.3, self.ceil - 0.1)
        self.walls["+z"] = "concrete"

    def side_wall(self, kit: Kit, side: int, clad: bool = True, openings=()):
        """-X (side -1) or +X (side 1): concrete, black timber battens outside when `clad`. `openings` are windows cut
        through it as (z0, z1, y0, y1)."""
        key = "-x" if side < 0 else "+x"
        self.walls[key] = "concrete"
        outer = self.x0 if side < 0 else self.x1
        inner = outer - side * WALL
        lo, hi = sorted((outer, inner))
        kit.wall("Shell", "x", lo, hi, self.z0 - 0.15, self.inner_z1, FOOT, self.ceil, CONCRETE, openings=openings)
        if clad:
            c0, c1 = sorted((outer, outer + side * 0.035))
            kit.box("Shell", (c0, -0.4, self.z0 - 0.15), (c1, self.ceil, self.z1), TIMBER, bevel=0.004, wall_run="v")
            kit.battens("Shell", "x", outer + side * 0.035, side, self.z0 - 0.15, self.z1, -0.4, self.ceil)
        kit.ties("Shell", "x", inner, -side, self.z0 + 0.1, self.inner_z1 - 0.1, 0.1, self.ceil - 0.1)

    def glass_side(self, kit: Kit, side: int, mullions=None):
        """-X or +X: glass floor to ceiling in black steel."""
        key = "-x" if side < 0 else "+x"
        self.walls[key] = "glass"
        plane = self.inner_x0 if side < 0 else self.inner_x1
        depth = self.inner_z1 - self.z0
        mullions = mullions if mullions is not None else _spread(self.z0, self.inner_z1, max(1, round(depth / 2.2) - 1))
        kit.glazing("Glass", "Frames", "x", plane, self.z0, self.inner_z1, 0.0, self.ceil, mullions=mullions,
                    transoms=(TRANSOM,), frame_d=0.12)

    def front_glass(self, kit: Kit, mullions=None):
        """-Z: the glass front with the door open in it."""
        span = self.inner_x1 - self.inner_x0
        if mullions is None:
            mullions = [m for m in _spread(self.inner_x0, self.inner_x1, max(1, round(span / 2.0) - 1))
                        if not (self.door[0] - 0.4 <= m <= self.door[1] + 0.4)]
        kit.glazing("Glass", "Frames", "z", self.z0, self.inner_x0, self.inner_x1, 0.0, self.ceil, mullions=mullions,
                    transoms=(TRANSOM,), openings=[self.door], frame_d=0.12)
        self.walls["-z"] = "glass"

    def roof(self, kit: Kit, slot: bool = False):
        """A flat roof of weathered timber over an oak soffit, oversailing the front glass by 1.3 m and the sides a
        little; with `slot`, a north-light slot of glass over the back wall, its upstand concrete."""
        x0, x1 = self.x0 - 0.35, self.x1 + 0.6
        front = self.z0 - OVERSAIL
        if slot:
            self.slot = (self.inner_z1 - 0.65, self.inner_z1)
            s0, s1 = self.slot
            kit.box("Shell", (x0, self.ceil, front), (x1, self.roof_top, s0), DECK, sides={"top": ROOF, "bottom": OAK},
                    bevel=0.03, floor_run="x", wall_run="h")
            kit.box("Shell", (x0, self.ceil, s1), (x1, self.roof_top, self.z1 + 0.25), DECK,
                    sides={"top": ROOF, "bottom": OAK}, bevel=0.03, floor_run="x", wall_run="h")
            kit.box("Shell", (x0, self.roof_top, s0 - 0.12), (x1, self.roof_top + 0.55, s0), CONCRETE, bevel=0.01)
            kit.quad("Glass", [(x0, self.roof_top + 0.55, s0), (x0, self.roof_top, s1), (x1, self.roof_top, s1),
                               (x1, self.roof_top + 0.55, s0)], GLASS)
        else:
            kit.box("Shell", (x0, self.ceil, front), (x1, self.roof_top, self.z1 + 0.25), DECK,
                    sides={"top": ROOF, "bottom": OAK}, bevel=0.03, floor_run="x", wall_run="h")

    def deck(self, kit: Kit, depth: float = DECK_DEPTH):
        """Timber boards before the front on the levelled rock, a concrete kerb under the outer edge, and
        Marker_Entrance on it before the door, facing out (where the path arrives)."""
        z0, z1 = self.z0 - depth, self.z0 - 0.06
        kit.boards("Deck", self.x0, self.x1, z0, z1, DECK_TOP, along="x")
        kit.box("Deck", (self.x0, -0.36, z0 - 0.04), (self.x1, DECK_TOP - 0.032, z0), CONCRETE, bevel=0.01, segments=1)
        kit.marker("Marker_Entrance", ((self.door[0] + self.door[1]) / 2, DECK_TOP, self.z0 - 0.6), 3.14159265)
        self.has_deck = True
        self.deck_z0 = z0

    def light_strip(self, kit: Kit):
        """A warm light strip along the front glass's head, inside."""
        kit.box("Lights", (self.inner_x0 + 0.1, self.ceil - 0.02, self.z0 + 0.22),
                (self.inner_x1 - 0.1, self.ceil, self.z0 + 0.28), LIGHT, bevel=0.0)

    def lamps(self, kit: Kit, points):
        """Lamp_1.. at (x, z) under the ceiling: the world hangs a warm light at each."""
        for index, (x, z) in enumerate(points):
            kit.marker(f"Lamp_{index + 1}", (x, self.ceil - 0.6, z), 0.0)

    def colliders(self, kit: Kit):
        """The floor, each wall (concrete or glass), the front glass with the doorway open (the transom over it), and
        the deck."""
        kit.collide((self.x0, -0.35, self.z0), (self.x1, 0.0, self.z1))
        if "+z" in self.walls:
            kit.collide((self.x0, 0.0, self.inner_z1), (self.x1, self.ceil, self.z1))
        for key, side in (("-x", -1), ("+x", 1)):
            kind = self.walls.get(key)
            if kind == "concrete":
                outer = self.x0 if side < 0 else self.x1
                lo, hi = sorted((outer, outer - side * WALL))
                kit.collide((lo, 0.0, self.z0 - 0.15), (hi, self.ceil, self.inner_z1))
            elif kind == "glass":
                plane = self.inner_x0 if side < 0 else self.inner_x1
                kit.collide((plane - 0.06, 0.0, self.z0), (plane + 0.06, self.ceil, self.inner_z1))
        if "-z" in self.walls:
            kit.collide((self.inner_x0, 0.0, self.z0 - 0.06), (self.door[0], self.ceil, self.z0 + 0.06))
            kit.collide((self.door[1], 0.0, self.z0 - 0.06), (self.inner_x1, self.ceil, self.z0 + 0.06))
            kit.collide((self.door[0], TRANSOM, self.z0 - 0.06), (self.door[1], self.ceil, self.z0 + 0.06))
        if self.has_deck:
            kit.collide((self.x0, DECK_TOP - 0.2, self.deck_z0), (self.x1, DECK_TOP, self.z0))

    def council(self, kit: Kit, seats: int = 5, radius: float = 2.0, centre=None, stools: bool = True):
        """A council's staging (council members who sit and deliberate in turns while the owner sits in): Marker_CouncilSpeaker before the back wall facing the room, Marker_CouncilSeat_1..N on an arc round
        the room's middle each facing the speaker's spot (agents homed here stand at them in order:
        scripts/world.gd building_home), and Marker_CouncilSeat_Owner nearest the door, facing the speaker too. With
        `stools`, a low oak stool at each seat (no collider: the walkers keep to the floor's navigation)."""
        import math
        cx = (self.inner_x0 + self.inner_x1) / 2 if centre is None else centre[0]
        cz = (self.z0 + self.inner_z1) / 2 if centre is None else centre[1]
        speaker = (cx, 0.0, min(self.inner_z1 - 0.9, cz + radius + 0.6))
        kit.marker("Marker_CouncilSpeaker", speaker, 0.0)

        def facing(x, z):
            return math.atan2(-(speaker[0] - x), -(speaker[2] - z))

        spots = []
        for k in range(seats):
            # An arc round the middle, opening toward the speaker (the back), from the left of the room to the right.
            angle = math.pi * (0.15 + 0.7 * k / max(1, seats - 1)) if seats > 1 else math.pi / 2
            x, z = cx - radius * math.cos(angle), cz - radius * 0.6 * math.sin(angle) + 0.4
            spots.append((f"Marker_CouncilSeat_{k + 1}", x, z))
        spots.append(("Marker_CouncilSeat_Owner", cx, cz - radius * 0.6 - 0.6))
        for name, x, z in spots:
            yaw = facing(x, z)
            kit.marker(name, (x, 0.0, z), yaw)
            if stools:
                # Just behind the seat's marker (a marker faces its -Z), so whoever stands there sits back onto it.
                sx, sz = x + 0.4 * math.sin(yaw), z + 0.4 * math.cos(yaw)
                kit.box("Shell", (sx - 0.22, 0.0, sz - 0.22), (sx + 0.22, 0.45, sz + 0.22), OAK, bevel=0.01, segments=1)
        return spots

    # ---- what the world needs to know (copy these into scripts/nordic/layout.gd) -----------------------------

    def floors(self) -> dict:
        """MODEL_FLOORS (the deck) and ROOM_FLOORS (the room), as layout.gd writes them: [[x, z, w, d], height]."""
        deck = [[round(self.x0, 3), round(self.deck_z0, 3), round(self.x1 - self.x0, 3), round(self.z0 - self.deck_z0 + 0.06, 3)],
                DECK_TOP] if self.has_deck else None
        room = [[round(self.inner_x0 + 0.05, 3), round(self.z0 + 0.1, 3), round(self.inner_x1 - self.inner_x0 - 0.1, 3),
                 round(self.inner_z1 - self.z0 - 0.15, 3)], 0.0]
        return {"deck": deck, "room": room}


def preview(width: float, depth: float) -> dict:
    """A preview camera from the path's end, three-quarter on the front, as the Lab's and the office's."""
    return {"camera": (width * 0.75, 1.6, -depth * 2.0), "target": (-0.5, 1.8, 0.0), "lens": 28.0,
            "ground": -0.06, "ground_size": 36.0, "ground_centre": (0.0, 0.0), "flat": max(width, depth),
            "water": -5.0, "lamp_power": 90.0, "sky": 0.7, "sky_rotation": 200.0, "exposure": -0.2}


def _spread(a: float, b: float, count: int) -> list[float]:
    """`count` points evenly between a and b (not at the ends)."""
    return [a + (b - a) * (k + 1) / (count + 1) for k in range(count)]
