"""The home base's props (DECISIONS 103): the owner's office and living room in the lodge's private wing. The same
language as the lodge's (oak, walnut, black steel, wool, linen, leather, brass); calm and livable, nothing that
pretends to work. The screens themselves are the world's real browser screens (scripts/browser/), never props.

Every prop's front faces -Z (where you sit, a drawer's face, the open side of a shelf), its origin at the centre of
its footprint on the floor.
"""
from __future__ import annotations

import math
import random

from mathutils import Matrix

from nordic_kit import Kit, v3
from shapes import at, book, cushion, lathe, pillow, torus, tube
import atlas

OAK = "nordic_oak"
WALNUT = "nordic_walnut"
STEEL = "nordic_steel_black"
LEATHER = "nordic_leather"
WOOL_DARK = "nordic_wool_dark"
LINEN = "nordic_linen"
BRASS = "nordic_brass"
CERAMIC = "nordic_ceramic"
STONEWARE = "nordic_stoneware"
GLASS = "nordic_glass"
RUBBER = "nordic_rubber"
SHADE = "nordic_shade"
ALU = "nordic_aluminium"
SOOT = "nordic_soot"


def desk(kit: Kit, w=1.9, d=0.85):
    """A writing desk: a thick oak top on two black steel sled frames, a slim oak drawer under the middle, a leather
    pad where the hands rest, a cable tray hidden under the back edge. 0.74 m high. The sitter's side is -Z."""
    p = "Desk"
    top = 0.74
    kit.box(p, (-w / 2, top - 0.035, -d / 2), (w / 2, top, d / 2), OAK, bevel=0.006, segments=2)
    for x in (-w / 2 + 0.1, w / 2 - 0.1):
        # A sled: two uprights joined by a foot and a rail under the top, flat bar steel.
        for z in (-d / 2 + 0.08, d / 2 - 0.08):
            kit.box(p, (x - 0.02, 0.02, z - 0.012), (x + 0.02, top - 0.035, z + 0.012), STEEL, bevel=0.003, segments=1)
        kit.box(p, (x - 0.02, 0.0, -d / 2 + 0.05), (x + 0.02, 0.02, d / 2 - 0.05), STEEL, bevel=0.003, segments=1)
        kit.box(p, (x - 0.02, top - 0.075, -d / 2 + 0.07), (x + 0.02, top - 0.035, d / 2 - 0.07), STEEL, bevel=0.003, segments=1)
    # The drawer, and its leather pull.
    kit.box(p, (-0.38, top - 0.12, -d / 2 + 0.04), (0.38, top - 0.035, d / 2 - 0.12), OAK, bevel=0.004, segments=1)
    kit.box(p, (-0.38, top - 0.115, -d / 2 + 0.036), (0.38, top - 0.112, -d / 2 + 0.04), SOOT, bevel=0)
    kit.box(p, (-0.06, top - 0.1, -d / 2 + 0.03), (0.06, top - 0.09, -d / 2 + 0.04), LEATHER, bevel=0)
    # A cable tray along the back, a steel lip.
    kit.box(p, (-w / 2 + 0.2, top - 0.13, d / 2 - 0.12), (w / 2 - 0.2, top - 0.125, d / 2 - 0.02), STEEL, bevel=0)
    kit.box(p, (-w / 2 + 0.2, top - 0.13, d / 2 - 0.025), (w / 2 - 0.2, top - 0.07, d / 2 - 0.02), STEEL, bevel=0)
    # (The leather mat and what lies on it are the desk set's: tools/blender/props/antiquities.py.)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, top, d / 2))


def desk_chair(kit: Kit):
    """A swivel desk chair: a five-star black base on casters and a column, a leather seat, an oak shell back with a
    leather cushion, oak arms on steel posts. The seat at 0.47 m. Faces -Z."""
    p = "DeskChair"
    # The base: five arms of cast steel from a hub, a caster under each tip.
    for k in range(5):
        a = math.radians(90.0 + 72.0 * k)
        tip = (math.cos(a) * 0.33, 0.07, -math.sin(a) * 0.33)
        tube(kit, p, [(0.0, 0.1, 0.0), tip], 0.016, ALU, sides=6)
        kit.box(p, (tip[0] - 0.02, 0.0, tip[2] - 0.03), (tip[0] + 0.02, 0.055, tip[2] + 0.03), RUBBER, bevel=0.012,
                segments=2)
    lathe(kit, p, [(0, 0.07), (0.045, 0.07), (0.05, 0.13), (0.0, 0.14)], ALU, sides=12)
    tube(kit, p, [(0.0, 0.13, 0.0), (0.0, 0.38, 0.0)], 0.026, STEEL, sides=10)
    kit.box(p, (-0.12, 0.38, -0.14), (0.12, 0.4, 0.14), STEEL, bevel=0.005, segments=1)
    # The seat: an oak pan and a leather cushion on it.
    kit.box(p, (-0.25, 0.4, -0.24), (0.25, 0.42, 0.22), OAK, bevel=0.008, segments=2)
    pillow(kit, p, (-0.25, 0.415, -0.25), (0.25, 0.48, 0.22), LEATHER, 0.03, (0.0, 0.008, 0.0), cuts=4)
    # The back: an oak shell curving round, leaning back a little, a leather cushion in it.
    lean = Matrix.Translation(v3(0.0, 0.46, 0.2)) @ Matrix.Rotation(0.16, 4, "X")
    r = 0.3
    for k in range(9):
        # The shell wraps round the sitter: its wings come forward (-Z) of its middle.
        a0 = math.radians(-50.0 + 100.0 * k / 9)
        a1 = math.radians(-50.0 + 100.0 * (k + 1) / 9)
        x0, z0 = math.sin(a0) * r, math.cos(a0) * r - r
        x1, z1 = math.sin(a1) * r, math.cos(a1) * r - r
        frame = Matrix.Translation(v3(x0, 0.0, z0)) @ Matrix.Rotation((a0 + a1) / 2, 4, "Y")
        kit.box(p, (0.0, 0.0, 0.0), (math.hypot(x1 - x0, z1 - z0) + 0.002, 0.42, 0.018), OAK, bevel=0.003,
                segments=1, matrix=lean @ frame)
    pillow(kit, p, (-0.19, 0.06, -0.06), (0.19, 0.38, -0.004), LEATHER, 0.03, (0.0, 0.0, 0.01), matrix=lean, cuts=4)
    # The arms.
    for sx in (-1, 1):
        x = sx * 0.27
        kit.box(p, (x - 0.012, 0.42, -0.02), (x + 0.012, 0.62, 0.02), STEEL, bevel=0.003, segments=1)
        kit.box(p, (x - 0.03, 0.62, -0.2), (x + 0.03, 0.645, 0.14), OAK, bevel=0.008, segments=2)
    kit.collide((-0.3, 0.0, -0.3), (0.3, 0.48, 0.3))
    kit.collide((-0.3, 0.48, 0.18), (0.3, 0.9, 0.32))


def desk_lamp(kit: Kit):
    """An architect's lamp in black steel: a weighted round foot, two arms with a spring, a deep shade lit warm
    inside; the bulb at Marker_Light. It leans out over the desk toward -Z."""
    p = "DeskLamp"
    # Seen from the chair (2026-10-08): a rounded foot with a brass switch, round arms, a knurled brass knob at the
    # elbow and the shade's joint, the spring in coils, the shade's rolled rim.
    lathe(kit, p, [(0, 0), (0.078, 0), (0.082, 0.006), (0.08, 0.018), (0.06, 0.026), (0.02, 0.03), (0, 0.03)], STEEL, sides=36)
    lathe(kit, p, [(0, 0), (0.007, 0), (0.007, 0.006), (0.005, 0.008), (0, 0.008)], BRASS, sides=12, matrix=at(0.05, 0.03, -0.03))
    elbow = (0.0, 0.42, 0.06)
    head = (0.0, 0.5, -0.26)
    tube(kit, p, [(0.0, 0.03, 0.0), elbow], 0.007, STEEL, sides=12)
    tube(kit, p, [elbow, head], 0.007, STEEL, sides=12)
    tube(kit, p, [(0.015, 0.08, 0.005), (0.015, 0.36, 0.05)], 0.004, BRASS, sides=8)
    for k in range(7):
        t = k / 7
        torus(kit, p, (0.015, 0.1 + 0.26 * t, 0.012 + 0.04 * t), 0.007, 0.0015, BRASS, sides=5, segments=10, axis="y")
    lathe(kit, p, [(0, 0), (0.014, 0), (0.014, 0.03), (0, 0.03)], BRASS, sides=16, matrix=at(*elbow) @ Matrix.Rotation(math.pi / 2, 4, "Z"))
    lathe(kit, p, [(0, 0), (0.016, 0), (0.016, 0.008), (0, 0.008)], BRASS, sides=16, matrix=at(elbow[0] + 0.014, elbow[1], elbow[2]) @ Matrix.Rotation(-math.pi / 2, 4, "Z"))
    shade = Matrix.Translation(v3(*head)) @ Matrix.Rotation(0.5, 4, "X")
    lathe(kit, p, [(0.078, -0.104), (0.076, -0.1), (0.035, 0.0), (0.02, 0.04), (0.0, 0.045)], STEEL, sides=32, matrix=shade)
    lathe(kit, p, [(0.0, 0.0), (0.033, -0.002), (0.074, -0.1)], SHADE, sides=32, matrix=shade)
    lathe(kit, p, [(0, 0), (0.012, 0), (0.012, 0.02), (0, 0.02)], BRASS, sides=12, matrix=shade @ Matrix.Translation(v3(0, 0.045, 0)))
    kit.marker("Marker_Light", (0.0, 0.42, -0.31))


def record_cabinet(kit: Kit, w=1.7, d=0.45, h=0.6):
    """A low oak record cabinet: four open bays of records standing spine out, a turntable on a walnut plinth on
    top (a black platter, a record, a tonearm), a stack of sleeves and a small plant beside it. Faces -Z."""
    p = "RecordCabinet"
    t = 0.025
    kit.box(p, (-w / 2 + 0.05, 0.0, -d / 2 + 0.05), (w / 2 - 0.05, 0.1, d / 2 - 0.03), STEEL, bevel=0)
    kit.box(p, (-w / 2, 0.1, d / 2 - 0.015), (w / 2, h, d / 2), OAK, bevel=0, wall_run="v")
    kit.box(p, (-w / 2, 0.1, -d / 2), (w / 2, 0.1 + t, d / 2), OAK, bevel=0.003, segments=1)
    kit.box(p, (-w / 2, h - t, -d / 2), (w / 2, h, d / 2), OAK, bevel=0.004, segments=1)
    bays = 4
    for k in range(bays + 1):
        x = -w / 2 + k * (w - t) / bays
        kit.box(p, (x, 0.1, -d / 2), (x + t, h - t, d / 2), OAK, bevel=0.002, segments=1, wall_run="v")
    rng = random.Random(77)
    inner = (w - t) / bays - t
    for k in range(bays):
        x0 = -w / 2 + t + k * (w - t) / bays
        s = rng.uniform(0.0, 0.02)
        while s < inner - 0.01:
            if rng.random() < 0.06:
                s += rng.uniform(0.03, 0.08)
                continue
            thick = rng.uniform(0.003, 0.008)
            # A sleeve: 31 cm square, its spine to the room, a spine cell of the atlas for its print.
            book(kit, "Records", (thick, 0.315, 0.315), rng.randrange(atlas.SPINES), rng.randrange(atlas.COVERS), "white",
                 Matrix.Translation(v3(x0 + s + thick / 2, 0.1 + t, -d / 2 + 0.03)) @ Matrix.Rotation(rng.uniform(-0.02, 0.02), 4, "Z"))
            s += thick + rng.uniform(0.0, 0.0015)
    # The turntable.
    tx, tz = -0.35, 0.0
    kit.box(p, (tx - 0.23, h, tz - 0.18), (tx + 0.23, h + 0.07, tz + 0.18), WALNUT, bevel=0.006, segments=2)
    lathe(kit, p, [(0, 0), (0.15, 0), (0.15, 0.018), (0, 0.018)], ALU, sides=32, matrix=at(tx - 0.04, h + 0.07, tz))
    lathe(kit, p, [(0, 0), (0.15, 0), (0.15, 0.002), (0, 0.002)], RUBBER, sides=32, matrix=at(tx - 0.04, h + 0.088, tz))
    lathe(kit, p, [(0, 0), (0.05, 0), (0.05, 0.0015), (0, 0.0015)], "nordic_paper", sides=20, matrix=at(tx - 0.04, h + 0.0905, tz))
    lathe(kit, p, [(0, 0), (0.022, 0), (0.022, 0.03), (0, 0.03)], ALU, sides=12, matrix=at(tx + 0.17, h + 0.07, tz - 0.12))
    tube(kit, p, [(tx + 0.17, h + 0.1, tz - 0.12), (tx + 0.15, h + 0.105, tz + 0.06), (tx + 0.06, h + 0.105, tz + 0.1)],
         0.004, ALU, sides=6)
    kit.box(p, (tx + 0.04, h + 0.095, tz + 0.085), (tx + 0.075, h + 0.11, tz + 0.115), STEEL, bevel=0)
    # A short stack of sleeves lying flat, a stoneware pot with a small plant.
    y = h
    for k in range(4):
        thick = 0.006
        book(kit, "Records", (thick, 0.315, 0.315), rng.randrange(atlas.SPINES), rng.randrange(atlas.COVERS), "white",
             Matrix.Translation(v3(0.22, y, -0.16)) @ Matrix.Rotation(rng.uniform(-0.12, 0.12), 4, "Y")
             @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Translation(v3(-thick / 2, -0.155, 0.0)), bottom=True)
        y += thick
    lathe(kit, p, [(0, 0), (0.07, 0), (0.08, 0.13), (0.075, 0.135), (0, 0.12)], STONEWARE, sides=16, matrix=at(0.62, h, 0.02))
    rng2 = random.Random(5)
    for k in range(9):
        a = 2 * math.pi * k / 9 + rng2.uniform(-0.2, 0.2)
        tip = (0.62 + math.cos(a) * 0.12, h + 0.22 + rng2.uniform(-0.05, 0.08), 0.02 + math.sin(a) * 0.12)
        tube(kit, p, [(0.62, h + 0.12, 0.02), tip], 0.006, "nordic_leaf", sides=4, radii=(0.012, 0.002))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def bar_cabinet(kit: Kit, w=1.2, d=0.46, h=0.92):
    """A walnut drinks cabinet: two doors below, an open top on brass feet with bottles and glasses on a brass tray,
    a small lamp's worth of warmth from the amber glass. Faces -Z."""
    p = "BarCabinet"
    kit.box(p, (-w / 2 + 0.04, 0.0, -d / 2 + 0.04), (w / 2 - 0.04, 0.08, d / 2 - 0.04), BRASS, bevel=0.004, segments=1)
    kit.box(p, (-w / 2, 0.08, -d / 2), (w / 2, h, d / 2), WALNUT, bevel=0.006, segments=2, wall_run="v")
    kit.box(p, (-0.002, 0.12, -d / 2 - 0.002), (0.002, h - 0.04, -d / 2), SOOT, bevel=0)
    for x in (-0.06, 0.06):
        kit.box(p, (x - 0.006, 0.45, -d / 2 - 0.03), (x + 0.006, 0.6, -d / 2), BRASS, bevel=0.002, segments=1)
    # The tray, the bottles and the glasses.
    kit.box(p, (-0.5, h, -0.18), (0.1, h + 0.012, 0.16), BRASS, bevel=0.003, segments=1)
    rng = random.Random(13)
    for k, (x, z) in enumerate(((-0.42, 0.06), (-0.3, 0.1), (-0.18, 0.04), (-0.36, -0.08), (-0.05, 0.08))):
        tall = rng.uniform(0.24, 0.32)
        r = rng.uniform(0.035, 0.045)
        lathe(kit, p, [(0, 0), (r, 0), (r, tall * 0.7), (r * 0.4, tall * 0.82), (r * 0.32, tall), (0, tall)], GLASS, sides=12,
              matrix=at(x, h + 0.012, z))
        lathe(kit, p, [(0, 0), (r * 0.94, 0), (r * 0.94, tall * rng.uniform(0.3, 0.6)), (0, tall * rng.uniform(0.3, 0.6))],
              "nordic_copper" if k % 2 else "nordic_oiled", sides=12, matrix=at(x, h + 0.014, z))
        lathe(kit, p, [(0, 0), (r * 0.36, 0), (r * 0.36, 0.025), (0, 0.025)], OAK, sides=8, matrix=at(x, h + 0.012 + tall, z))
    for x, z in ((-0.08, -0.1), (0.02, -0.08)):
        lathe(kit, p, [(0, 0), (0.035, 0), (0.038, 0.09), (0.0, 0.09)], GLASS, sides=12, matrix=at(x, h + 0.012, z))
    # A stoneware bowl and a short stack of books at the other end.
    lathe(kit, p, [(0, 0), (0.06, 0), (0.12, 0.06), (0.115, 0.065), (0, 0.01)], STONEWARE, sides=16, matrix=at(0.38, h, 0.0))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


MODELS = {
    "desk": {"build": desk, "group": "home"},
    "desk_chair": {"build": desk_chair, "group": "home"},
    "desk_lamp": {"build": desk_lamp, "group": "home", "light": True},
    "record_cabinet": {"build": record_cabinet, "group": "home"},
    "bar_cabinet": {"build": bar_cabinet, "group": "home"},
}
