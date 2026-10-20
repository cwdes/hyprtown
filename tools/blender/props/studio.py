"""The Mason's studio (DECISIONS 186): what stands on the plinth at its far end, where the glass model of the world was
(scripts/nordic/interiors/builders_hall.gd). Procedural, our own: no downloads. Each prop's front faces -Z, its origin
at the centre of its footprint on the floor (here the plinth's top).

    doric_capital      a plaster cast of a Doric capital on a drum of its fluted shaft, the kind an architect's studio
                       keeps (the antique beside the concrete): twenty flutes meeting in sharp arrises,
                       the shaft's taper, three annulets at the necking, the echinus's curve, the square abacus
    material_samples   the world's materials as a model maker keeps them, laid out on the plinth round the capital: a
                       board-formed concrete block with a tie hole, a sawn oak block on end, a pane of glass in a black
                       steel shoe, a copper sheet leaning on a length of copper tube, and a split granite block
"""
from __future__ import annotations

import math

from mathutils import Matrix

from nordic_kit import Kit
from shapes import at, lathe, loft, tube

PLASTER = "nordic_plaster"
CONCRETE = "nordic_concrete"
OAK = "nordic_oak"
GLASS = "nordic_glass"
STEEL = "nordic_steel_black"
COPPER = "nordic_copper"
GRANITE = "nordic_granite"


def _fluted(radius: float, y: float, flutes: int = 20, depth: float = 0.022, per: int = 6):
    """A ring round a fluted shaft at height y: `flutes` shallow concave channels meeting in sharp arrises (the Doric
    way: no fillet between them), `per` points across each channel."""
    ring = []
    for f in range(flutes):
        for k in range(per):
            t = k / per
            a = 2 * math.pi * (f + t) / flutes
            # A channel is an arc: deepest at its middle, the arris (t = 0) at the full radius.
            r = radius - depth * math.sin(math.pi * t)
            ring.append((math.cos(a) * r, y, math.sin(a) * r))
    return ring


def doric_capital(kit: Kit):
    """A plaster cast of a Doric capital (after the Parthenon's proportions, at about half size) on a drum of its
    fluted shaft. 0.88 m tall, the abacus 0.74 m square."""
    p = "Capital"
    drum_h = 0.5
    r0, r1 = 0.29, 0.275
    # The drum: fluted, tapering a little (the shaft's entasis over this short length is a straight taper).
    rings = [_fluted(r0 + (r1 - r0) * k / 4, drum_h * k / 4) for k in range(5)]
    loft(kit, p, rings, PLASTER, smooth=False)
    # The necking: the flutes run on to the hypotrachelion's groove, then three annulets step out under the echinus.
    lathe(kit, p, [(r1 - 0.012, drum_h), (r1 - 0.012, drum_h + 0.012), (r1, drum_h + 0.014), (r1, drum_h + 0.07),
                   (r1 + 0.008, drum_h + 0.074), (r1 + 0.008, drum_h + 0.084), (r1 + 0.016, drum_h + 0.088),
                   (r1 + 0.016, drum_h + 0.098), (r1 + 0.024, drum_h + 0.102), (r1 + 0.024, drum_h + 0.112)],
          PLASTER, sides=60, crease=30.0)
    # The echinus: a firm curve out from the annulets to under the abacus, nearly straight, turning in at its top.
    y0 = drum_h + 0.112
    echinus = [(r1 + 0.024, y0), (r1 + 0.05, y0 + 0.03), (r1 + 0.075, y0 + 0.06), (r1 + 0.095, y0 + 0.088),
               (r1 + 0.104, y0 + 0.108), (r1 + 0.102, y0 + 0.12), (0.0, y0 + 0.12)]
    lathe(kit, p, echinus, PLASTER, sides=60, crease=50.0)
    # The abacus: a plain square slab.
    top = y0 + 0.12
    half = 0.37
    kit.box(p, (-half, top, -half), (half, top + 0.13, half), PLASTER, bevel=0.006, segments=1)
    kit.collide((-half, 0.0, -half), (half, top + 0.13, half))


def material_samples(kit: Kit):
    """The world's materials as samples on the plinth, about 2 m by 1.6 m round its middle (where the capital stands,
    left clear): concrete, oak, glass, copper and granite, each a piece a hand could lift or nearly."""
    # Board-formed concrete: a block 0.42 m on a side with a tie hole, its boards' lines in the photograph's grain.
    m = at(0.82, 0.0, 0.72, 0.32)
    kit.box("Concrete", (-0.21, 0.0, -0.21), (0.21, 0.42, 0.21), CONCRETE, bevel=0.012, segments=1, matrix=m)
    tube(kit, "Concrete", [m @ Matrix.Translation((0.0, 0.25, -0.215)).to_translation(),
                           m @ Matrix.Translation((0.0, 0.25, -0.17)).to_translation()], 0.012, STEEL, sides=10)
    # Sawn oak on end, a little taller than it is wide, and a thin offcut leaning on it.
    m = at(0.95, 0.0, -0.62, -0.22)
    kit.box("Oak", (-0.12, 0.0, -0.15), (0.12, 0.6, 0.15), OAK, bevel=0.004, segments=1, matrix=m)
    lean = m @ Matrix.Translation((0.0, 0.0, -0.2)) @ Matrix.Rotation(math.radians(-14.0), 4, "X")
    kit.box("Oak", (-0.1, 0.0, -0.012), (0.1, 0.46, 0.012), OAK, bevel=0.002, segments=1, matrix=lean)
    # Glass: a pane standing in a black steel shoe.
    m = at(-0.92, 0.0, 0.75, 0.25)
    kit.box("Glass", (-0.32, 0.0, -0.05), (0.32, 0.05, 0.05), STEEL, bevel=0.004, segments=1, matrix=m)
    kit.box("Glass", (-0.3, 0.05, -0.008), (0.3, 0.8, 0.008), GLASS, bevel=0.0, segments=1, matrix=m)
    # Copper: a sheet leaning on a length of tube lying on the plinth.
    m = at(-0.9, 0.0, -0.66, -0.35)
    tube(kit, "Copper", [m @ Matrix.Translation((-0.38, 0.032, 0.12)).to_translation(),
                         m @ Matrix.Translation((0.38, 0.032, 0.12)).to_translation()], 0.032, COPPER, sides=16)
    sheet = m @ Matrix.Translation((0.0, 0.0, -0.06)) @ Matrix.Rotation(math.radians(18.0), 4, "X")
    kit.box("Copper", (-0.26, 0.0, -0.003), (0.26, 0.58, 0.003), COPPER, bevel=0.0, segments=1, matrix=sheet)
    # Granite: a split block, low, its top a little rough.
    m = at(0.05, 0.0, -0.95, 0.1)
    kit.box("Granite", (-0.25, 0.0, -0.13), (0.25, 0.2, 0.13), GRANITE, bevel=0.02, segments=2, matrix=m)


MODELS = {
    "doric_capital": {"build": doric_capital, "group": "studio"},
    "material_samples": {"build": material_samples, "group": "studio"},
}
