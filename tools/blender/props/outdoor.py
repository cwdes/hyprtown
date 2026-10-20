"""The outdoor props: what makes the decks, the jetty and the paths look lived in (03, 04, 06).

Deck furniture after 03 (a low lounge chair and sofa in dark oiled wood with grey wool cushions, a round black side
table, low lanterns), firewood under the eaves, planters of low grasses, door and deck lanterns (warm, dimmer than the
windows), by the water rope, fish crates, a creel, oars and a canvas-skinned canoe on a rack, and along the paths a
handcart, a weathered bench, stepping stones, a rain barrel and cairns.
"""
from __future__ import annotations

import math
import random

from mathutils import Matrix, Vector

from nordic_kit import Kit, v3
from shapes import PropKit, at, blade, cushion, lathe, loft, stone, torus, tube, tuft

FRAME = "nordic_oiled"
STEEL = "nordic_steel_black"
WOOL = "nordic_wool"
WOOL_DARK = "nordic_wool_dark"
DECK = "nordic_deck"
RAW = "nordic_formwork"
TIMBER = "nordic_timber_black"
GLOW = "nordic_lantern"


def beam(kit, part, a, b, w, h, material=FRAME, bevel=0.006):
    kit.beam(part, a, b, w, h, material, bevel=bevel, segments=1)


# ---- deck furniture ---------------------------------------------------------------------------------------

def deck_chair(kit: Kit):
    """A low lounge chair (03): dark oiled frame on runners, a deep grey wool seat and back. Faces -Z."""
    p = "DeckChair"
    for x in (-0.33, 0.33):
        beam(kit, p, (x, 0.025, -0.39), (x, 0.025, 0.39), 0.05, 0.05)                 # runner
        beam(kit, p, (x, 0.05, -0.33), (x, 0.56, -0.31), 0.05, 0.05)                  # front post
        beam(kit, p, (x, 0.05, 0.3), (x, 0.66, 0.4), 0.05, 0.05)                      # rear post, raked
        beam(kit, p, (x, 0.585, -0.4), (x, 0.585, 0.36), 0.065, 0.035)                # arm
    beam(kit, p, (-0.33, 0.27, -0.31), (0.33, 0.27, -0.31), 0.04, 0.06)
    beam(kit, p, (-0.33, 0.27, 0.3), (0.33, 0.27, 0.3), 0.04, 0.06)
    cushion(kit, p, (-0.3, 0.3, -0.34), (0.3, 0.43, 0.27), WOOL, 0.05)
    tilt = Matrix.Translation(v3(0, 0.38, 0.17)) @ Matrix.Rotation(0.28, 4, "X")
    cushion(kit, p, (-0.29, 0.0, 0.0), (0.29, 0.4, 0.13), WOOL, 0.05, matrix=tilt)
    kit.collide((-0.36, 0.0, -0.4), (0.36, 0.43, 0.4))


def lounge_sofa(kit: Kit):
    """A low outdoor sofa for two or three (03): oiled frame, wool cushions, two loose pillows. Faces -Z."""
    p = "LoungeSofa"
    w, d = 2.1, 0.86
    for x in (-w / 2 + 0.04, w / 2 - 0.04):
        for z in (-d / 2 + 0.05, d / 2 - 0.05):
            kit.box(p, (x - 0.025, 0.0, z - 0.025), (x + 0.025, 0.12, z + 0.025), FRAME, bevel=0.005, segments=1)
    kit.box(p, (-w / 2, 0.12, -d / 2), (w / 2, 0.24, d / 2), FRAME, bevel=0.012, segments=1)
    for x in (-w / 2, w / 2 - 0.09):
        kit.box(p, (x, 0.24, -d / 2), (x + 0.09, 0.56, d / 2), FRAME, bevel=0.012, segments=1)
    kit.box(p, (-w / 2 + 0.09, 0.24, d / 2 - 0.1), (w / 2 - 0.09, 0.62, d / 2), FRAME, bevel=0.012, segments=1)
    inner = w - 0.18
    for k in range(2):
        x0 = -w / 2 + 0.09 + inner * k / 2 + 0.006
        x1 = x0 + inner / 2 - 0.012
        cushion(kit, p, (x0, 0.24, -d / 2 + 0.01), (x1, 0.4, d / 2 - 0.1), WOOL, 0.055)
        tilt = Matrix.Translation(v3(0, 0.4, d / 2 - 0.2)) @ Matrix.Rotation(0.22, 4, "X")
        cushion(kit, p, (x0, 0.0, -0.16), (x1, 0.38, 0.0), WOOL, 0.055, matrix=tilt)
    for x, turn, mat in ((-0.72, 0.35, WOOL_DARK), (0.78, -0.3, "nordic_linen")):
        pillow = Matrix.Translation(v3(x, 0.55, d / 2 - 0.36)) @ Matrix.Rotation(turn, 4, "Y") @ Matrix.Rotation(0.25, 4, "X")
        cushion(kit, p, (-0.21, -0.2, -0.07), (0.21, 0.2, 0.07), mat, 0.06, matrix=pillow)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, 0.42, d / 2))
    kit.collide((-w / 2, 0.42, d / 2 - 0.12), (w / 2, 0.62, d / 2))


def side_table(kit: Kit):
    """A round black steel side table (03), 0.5 m high."""
    p = "SideTable"
    lathe(kit, p, [(0.0, 0.0), (0.17, 0.0), (0.17, 0.012), (0.03, 0.02), (0.02, 0.47), (0.25, 0.47), (0.26, 0.49),
                   (0.0, 0.49)], STEEL, sides=24)
    kit.collide((-0.24, 0.0, -0.24), (0.24, 0.49, 0.24))


def low_table(kit: Kit):
    """A low slatted table of oiled wood, 1.1 x 0.6 m, 0.38 m high."""
    p = "LowTable"
    for k in range(6):
        z = -0.3 + k * 0.1 + 0.005
        kit.box(p, (-0.55, 0.35, z), (0.55, 0.38, z + 0.09), FRAME, bevel=0.004, segments=1)
    for x in (-0.47, 0.47):
        kit.box(p, (x - 0.03, 0.0, -0.28), (x + 0.03, 0.35, -0.22), FRAME, bevel=0.004, segments=1)
        kit.box(p, (x - 0.03, 0.0, 0.22), (x + 0.03, 0.35, 0.28), FRAME, bevel=0.004, segments=1)
        kit.box(p, (x - 0.025, 0.3, -0.28), (x + 0.025, 0.35, 0.28), FRAME, bevel=0.004, segments=1)
    kit.collide((-0.55, 0.0, -0.3), (0.55, 0.38, 0.3))


def lantern_body(kit, p, w, h, y0=0.0, handle=True):
    """A square black steel lantern: frosted glass on four sides lit from inside, a cap, a ring to carry it."""
    t = 0.012
    kit.box(p, (-w / 2, y0, -w / 2), (w / 2, y0 + 0.03, w / 2), STEEL, bevel=0.004, segments=1)
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * (w / 2 - t / 2), sz * (w / 2 - t / 2)
            kit.box(p, (x - t / 2, y0 + 0.03, z - t / 2), (x + t / 2, y0 + h - 0.04, z + t / 2), STEEL, bevel=0)
    g = w / 2 - t * 0.6
    kit.box(p, (-g, y0 + 0.03, -g), (g, y0 + h - 0.04, g), GLOW, bevel=0)
    kit.box(p, (-w / 2 - 0.008, y0 + h - 0.04, -w / 2 - 0.008), (w / 2 + 0.008, y0 + h - 0.015, w / 2 + 0.008), STEEL, bevel=0.004, segments=1)
    kit.prism(p, [(-w / 2, -w / 2), (w / 2, -w / 2), (w / 2, w / 2), (-w / 2, w / 2)], "y", y0 + h - 0.015, y0 + h, STEEL)
    lathe(kit, p, [(0.0, y0 + h), (w * 0.22, y0 + h), (0.0, y0 + h + w * 0.22)], STEEL, sides=4, turn=math.pi / 4)
    if handle:
        torus(kit, p, (0, y0 + h + w * 0.32, 0), w * 0.16, 0.005, STEEL, sides=5, segments=12, axis="z")
    kit.marker("Marker_Light", (0.0, y0 + h * 0.45, 0.0))


def deck_lantern(kit: Kit):
    """A lantern standing on a deck or a table (03, 06): 0.16 m square, 0.36 m high, lit warm and low."""
    lantern_body(kit, "DeckLantern", 0.16, 0.36)


def door_lantern(kit: Kit):
    """A lantern on the wall by a door: a black bracket from the wall (the origin, on the wall's face, the lantern
    out along -Z), the lantern hanging under it. Warm, and dimmer than the windows."""
    p = "DoorLantern"
    kit.box(p, (-0.05, -0.12, -0.012), (0.05, 0.12, 0.0), STEEL, bevel=0.003, segments=1)
    beam(kit, p, (0.0, 0.06, -0.012), (0.0, 0.06, -0.2), 0.016, 0.016, STEEL, bevel=0)
    beam(kit, p, (0.0, -0.06, -0.012), (0.0, 0.055, -0.15), 0.012, 0.012, STEEL, bevel=0)
    kit.box(p, (-0.006, -0.02, -0.206), (0.006, 0.06, -0.194), STEEL, bevel=0)
    # The lantern hangs under the bracket's end, out from the wall.
    sub = PropKit("door_lantern_body")
    lantern_body(sub, "Body", 0.14, 0.28, handle=False)
    merge_into(kit, p, sub, Matrix.Translation(v3(0.0, -0.32, -0.2)))
    kit.marker("Marker_Light", (0.0, -0.32 + 0.12, -0.2))


# ---- firewood ---------------------------------------------------------------------------------------------

def log(kit, p, outline, kinds, z0, z1, matrix):
    """A split log along Z: outline [(x, y)] round its section, kinds[i] 'bark' or 'split' for the side from point
    i to i + 1; the sawn ends pale."""
    import bmesh
    part = kit.part(p)
    tmp, tmp_uv = kit._scratch()
    front = [tmp.verts.new((x, y, z0)) for x, y in outline]
    back = [tmp.verts.new((x, y, z1)) for x, y in outline]
    end = part.slot("nordic_split_wood")
    centre = sum((Vector((x, y)) for x, y in outline), Vector((0, 0))) / len(outline)
    for ring, sign in ((front, -1), (back, 1)):
        face = tmp.faces.new(ring)
        face.material_index = end
        face.normal_update()
        if face.normal.z * sign < 0:
            face.normal_flip()
    for i in range(len(outline)):
        j = (i + 1) % len(outline)
        face = tmp.faces.new((front[i], front[j], back[j], back[i]))
        face.material_index = part.slot("nordic_bark" if kinds[i] == "bark" else "nordic_split_wood")
        face.smooth = kinds[i] == "bark"
        face.normal_update()
        mid = Vector(((outline[i][0] + outline[j][0]) / 2, (outline[i][1] + outline[j][1]) / 2)) - centre
        if face.normal.x * mid.x + face.normal.y * mid.y < 0:
            face.normal_flip()
    kit._uv(part, tmp, tmp_uv, floor_run="z", wall_run="v")
    kit._merge(part, tmp, tmp_uv, matrix)


def split_section(rng, radius, kind):
    """A log's section: a whole round, a half or a quarter (the split faces flat)."""
    arc = {"round": (0, 2 * math.pi), "half": (0, math.pi), "quarter": (0, math.pi / 2)}[kind]
    steps = {"round": 7, "half": 5, "quarter": 3}[kind]
    pts, kinds = [], []
    if kind != "round":
        pts.append((0.0, 0.0))
        kinds.append("split")
    for k in range(steps + (1 if kind != "round" else 0)):
        a = arc[0] + (arc[1] - arc[0]) * k / steps
        r = radius * rng.uniform(0.92, 1.05)
        pts.append((math.cos(a) * r, math.sin(a) * r))
        kinds.append("bark")
    if kind != "round":
        kinds[-1] = "split"
    return pts, kinds


def firewood_stack(kit: Kit, length=1.5, height=1.05, depth=0.42, seed=3):
    """Split birch and pine stacked between two black timber end frames, for under the eaves. Along X, its face
    (the sawn ends) to -Z."""
    p = "Firewood"
    rng = random.Random(seed)
    for x in (-length / 2 - 0.04, length / 2 + 0.04):
        for z in (-depth / 2 + 0.03, depth / 2 - 0.03):
            kit.box(p, (x - 0.035, 0.0, z - 0.035), (x + 0.035, height + 0.06, z + 0.035), TIMBER, bevel=0.005, segments=1)
        kit.box(p, (x - 0.035, height + 0.03, -depth / 2), (x + 0.035, height + 0.08, depth / 2), TIMBER, bevel=0.005, segments=1)
    for z in (-depth / 2 + 0.06, depth / 2 - 0.06):
        kit.box(p, (-length / 2 - 0.06, 0.0, z - 0.035), (length / 2 + 0.06, 0.07, z + 0.035), TIMBER, bevel=0.005, segments=1)
    y = 0.07
    row = 0
    while y < height - 0.05:
        x = -length / 2 + rng.uniform(0.0, 0.04)
        tallest = 0.0
        while x < length / 2 - 0.06:
            kind = rng.choices(["round", "half", "quarter"], [2, 4, 3])[0]
            r = rng.uniform(0.055, 0.085) if kind == "round" else rng.uniform(0.07, 0.11)
            pts, kinds = split_section(rng, r, kind)
            turn = rng.uniform(0, 2 * math.pi)
            c, s = math.cos(turn), math.sin(turn)
            pts = [(px * c - py * s, px * s + py * c) for px, py in pts]
            lo_x = min(px for px, _ in pts)
            hi_x = max(px for px, _ in pts)
            lo_y = min(py for _, py in pts)
            hi_y = max(py for _, py in pts)
            if x + (hi_x - lo_x) > length / 2:
                break
            z0 = -depth / 2 + rng.uniform(-0.03, 0.02)
            z1 = depth / 2 + rng.uniform(-0.02, 0.03)
            log(kit, p, pts, kinds, z0, z1, Matrix.Translation(v3(x - lo_x, y - lo_y, 0.0)))
            tallest = max(tallest, hi_y - lo_y)
            x += (hi_x - lo_x) + rng.uniform(0.0, 0.01)
        y += tallest * 0.86
        row += 1
    kit.collide((-length / 2 - 0.08, 0.0, -depth / 2), (length / 2 + 0.08, height + 0.08, depth / 2))


# ---- planters ---------------------------------------------------------------------------------------------

def planter(kit: Kit):
    """A long board-formed concrete planter, 1.2 x 0.42 m, 0.5 m high, of low dry grasses."""
    p = "Planter"
    kit.box(p, (-0.6, 0.0, -0.21), (0.6, 0.5, 0.21), "nordic_concrete", bevel=0.015, segments=1,
            sides={"top": "nordic_concrete"})
    kit.box(p, (-0.56, 0.42, -0.17), (0.56, 0.4805, 0.17), "nordic_soil", bevel=0)
    rng = random.Random(9)
    for k in range(9):
        x = -0.48 + k * 0.12 + rng.uniform(-0.03, 0.03)
        tuft(kit, p, (x, 0.48, rng.uniform(-0.08, 0.08)), rng, height=rng.uniform(0.32, 0.5), blades=20, spread=0.14, width=0.016)
    kit.collide((-0.6, 0.0, -0.21), (0.6, 0.5, 0.21))


def grass_pot(kit: Kit):
    """A round dark stoneware pot of grass, 0.5 m across."""
    p = "GrassPot"
    lathe(kit, p, [(0.0, 0.0), (0.19, 0.0), (0.25, 0.36), (0.26, 0.4), (0.235, 0.4), (0.225, 0.37), (0.0, 0.37)],
          "nordic_stoneware", sides=20)
    kit.disc(p, (0, 0.371, 0), (0, 1, 0), 0.226, "nordic_soil", sides=20)
    rng = random.Random(4)
    for k in range(6):
        a = k * 1.05 + rng.uniform(0, 0.4)
        r = 0.04 + (k % 2) * 0.1
        tuft(kit, p, (math.cos(a) * r, 0.37, math.sin(a) * r), rng, height=rng.uniform(0.35, 0.55), blades=12, spread=0.12)
    kit.collide((-0.24, 0.0, -0.24), (0.24, 0.4, 0.24))


# ---- by the water ------------------------------------------------------------------------------------------

def rope_coil(kit: Kit):
    """A coil of hemp rope lying flat, about 0.5 m across, a loose end trailing to +X."""
    p = "RopeCoil"
    pts = []
    turns, per = 4.5, 18
    for k in range(int(turns * per) + 1):
        a = 2 * math.pi * k / per
        r = 0.07 + 0.165 * k / (turns * per)
        y = 0.02 + 0.005 * math.sin(a * 3) + (0.03 if k > turns * per * 0.82 else 0.0)
        pts.append((math.cos(a) * r, y, math.sin(a) * r))
    end = Vector(pts[-1])
    for k in range(1, 6):
        pts.append((end.x + 0.08 * k, 0.02, end.z + 0.03 * math.sin(k)))
    tube(kit, p, pts, 0.018, "nordic_rope", sides=6)


def fish_crate(kit: Kit):
    """A slatted crate of raw timber, 0.62 x 0.4 m, 0.3 m high: for nets and floats, stackable."""
    p = "FishCrate"
    w, d, h = 0.62, 0.4, 0.3
    t = 0.018
    for y0 in (0.01, 0.11, 0.21):
        for z in (-d / 2, d / 2 - t):
            kit.box(p, (-w / 2, y0, z), (w / 2, y0 + 0.08, z + t), RAW, bevel=0.002, segments=1)
        for x in (-w / 2, w / 2 - t):
            kit.box(p, (x, y0, -d / 2 + t), (x + t, y0 + 0.08, d / 2 - t), RAW, bevel=0.002, segments=1)
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * (w / 2 - t - 0.02), sz * (d / 2 - t - 0.02)
            kit.box(p, (x - 0.02, 0.0, z - 0.02), (x + 0.02, h, z + 0.02), RAW, bevel=0.002, segments=1)
    for k in range(4):
        x = -w / 2 + t + k * (w - 2 * t) / 4 + 0.01
        kit.box(p, (x, 0.0, -d / 2 + t), (x + (w - 2 * t) / 4 - 0.02, 0.012, d / 2 - t), RAW, bevel=0)
    # A coil of net float line in it: two cork floats on rope.
    tube(kit, p, [(-0.2, 0.05, -0.1), (-0.05, 0.08, 0.05), (0.15, 0.06, -0.05), (0.2, 0.09, 0.1)], 0.008, "nordic_rope", sides=5)
    for x in (-0.12, 0.08):
        lathe(kit, p, [(0.0, -0.03), (0.035, -0.03), (0.035, 0.03), (0.0, 0.03)], "nordic_kraft", sides=8,
              matrix=at(x, 0.09, 0.0) @ Matrix.Rotation(math.pi / 2, 4, "X"))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def creel(kit: Kit):
    """A lobster creel: a slatted base, three hoops and netting of tarred line, 0.62 x 0.42 m."""
    p = "Creel"
    w, d, r = 0.62, 0.42, 0.21
    for z in (-d / 2, -0.07, 0.07, d / 2 - 0.05):
        kit.box(p, (-w / 2, 0.0, z), (w / 2, 0.025, z + 0.05), DECK, bevel=0.003, segments=1, floor_run="x")
    for x in (-w / 2, w / 2 - 0.04):
        kit.box(p, (x, 0.025, -d / 2), (x + 0.04, 0.05, d / 2), DECK, bevel=0.003, segments=1, floor_run="z")
    hoops = (-0.27, 0.0, 0.27)
    for x in hoops:
        pts = [(x, 0.04 + r * math.sin(math.pi * k / 12), -r * math.cos(math.pi * k / 12)) for k in range(13)]
        tube(kit, p, pts, 0.008, "nordic_rubber", sides=5)
    for k in range(1, 12):
        a = math.pi * k / 12
        y, z = 0.04 + r * math.sin(a), -r * math.cos(a)
        tube(kit, p, [(hoops[0], y, z), (hoops[-1], y, z)], 0.0025, "nordic_rope", sides=3, caps=False)
    for x in (hoops[0], hoops[-1]):
        for k in range(1, 5):
            y = 0.04 + r * k / 5
            half = math.sqrt(max(0.0, r * r - (y - 0.04) ** 2))
            tube(kit, p, [(x, y, -half), (x, y, half)], 0.0025, "nordic_rope", sides=3, caps=False)
        for k in range(-3, 4):
            z = r * k / 4
            top = 0.04 + math.sqrt(max(0.0, r * r - z * z))
            tube(kit, p, [(x, 0.04, z), (x, top, z)], 0.0025, "nordic_rope", sides=3, caps=False)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, 0.25, d / 2))


def oar(kit: Kit):
    """An oar, 2.4 m, lying along +X (the blade at +X), on y = 0."""
    p = "Oar"
    r = 0.022
    lathe(kit, p, [(0.0, 0.0), (0.018, 0.0), (0.02, 0.02), (0.017, 0.2), (0.024, 0.24), (r, 0.9), (r, 1.4), (0.018, 1.75),
                   (0.0, 1.76)], "nordic_oak", sides=8, matrix=at(-1.2, r, 0.0) @ Matrix.Rotation(-math.pi / 2, 4, "Z"))
    # The blade: flat, tapering from the loom.
    outline = [(0.5, -0.02), (0.56, -0.07), (1.15, -0.075), (1.2, -0.05), (1.2, 0.05), (1.15, 0.075), (0.56, 0.07), (0.5, 0.02)]
    kit.prism(p, outline, "y", r - 0.008, r + 0.008, "nordic_oak", bevel=0.003, segments=1)
    kit.box(p, (0.15, r - 0.03, -0.026), (0.3, r + 0.026, 0.026), "nordic_leather", bevel=0.004, segments=1)


def oars(kit: Kit):
    """A pair of oars lying side by side."""
    oar(kit)
    second = PropKit("oar2")
    oar(second)
    merge_into(kit, "Oar", second, at(0.08, 0.0, 0.13, 0.05))


def canoe_rack(kit: Kit):
    """A canvas-skinned canoe, 4.6 m, upside down on a black timber rack: along X, 0.95 m to its keel."""
    p = "CanoeRack"
    for x in (-1.25, 1.25):
        for sz in (-1, 1):
            beam(kit, p, (x, 0.0, sz * 0.42), (x, 0.62, sz * 0.12), 0.06, 0.06, TIMBER)
        beam(kit, p, (x, 0.6, -0.32), (x, 0.6, 0.32), 0.06, 0.07, TIMBER)
        beam(kit, p, (x, 0.22, -0.34), (x, 0.22, 0.34), 0.04, 0.05, TIMBER)
    beam(kit, p, (-1.25, 0.22, 0.0), (1.25, 0.22, 0.0), 0.05, 0.05, TIMBER)
    length, beam_w, depth = 4.6, 0.43, 0.36
    sections, rim = 22, 0.635
    outer, inner = [], []
    for i in range(sections + 1):
        t = -1 + 2 * i / sections
        x = t * length / 2
        half = beam_w * max(0.02, (1 - abs(t) ** 2.4)) ** 0.6
        d = depth * (1 - 0.25 * abs(t) ** 3)
        sheer = 0.13 * abs(t) ** 2.2
        ring_o, ring_i = [], []
        for k in range(11):
            a = math.pi * k / 10
            px = x
            pz = -math.cos(a) * half
            py = rim - sheer + math.sin(a) ** 0.85 * d
            ring_o.append((px, py, pz))
            ring_i.append((px, py - 0.008, pz * 0.96))
        outer.append(ring_o)
        inner.append(ring_i)
    loft(kit, p, outer, "nordic_canvas_painted", close_ends=False)
    # The inside (seen from under the hull): ribs and planking in oak, facing in.
    loft(kit, "CanoeInside", inner, "nordic_oak", close_ends=False)
    inside = kit.parts["CanoeInside"]
    for face in inside.bm.faces:
        face.normal_flip()
    gunwale = [Vector(ring[0]) for ring in outer]
    gunwale2 = [Vector(ring[-1]) for ring in outer]
    tube(kit, p, gunwale, 0.014, "nordic_oak", sides=5)
    tube(kit, p, gunwale2, 0.014, "nordic_oak", sides=5)
    kit.collide((-1.3, 0.0, -0.45), (1.3, 0.65, 0.45))
    kit.collide((-length / 2, rim - 0.06, -beam_w), (length / 2, rim + depth, beam_w))


def merge_into(kit: Kit, name: str, sub: Kit, matrix: Matrix | None = None):
    """Copies every part of `sub` (moved by matrix) into `kit`'s part `name`, keeping materials and UVs."""
    import bmesh
    target = kit.part(name)
    for part in sub.parts.values():
        if matrix is not None:
            bmesh.ops.transform(part.bm, matrix=matrix, verts=list(part.bm.verts))
        mapping = {}
        for vert in part.bm.verts:
            mapping[vert] = target.bm.verts.new(vert.co)
        for face in part.bm.faces:
            try:
                new = target.bm.faces.new([mapping[v] for v in face.verts])
            except ValueError:
                continue
            new.material_index = target.slot(part.materials[face.material_index])
            new.smooth = face.smooth
            for loop, source in zip(new.loops, face.loops):
                loop[target.uv].uv = source[part.uv].uv


# ---- along the paths ----------------------------------------------------------------------------------------

def wheel(kit, p, centre, radius, width, spokes=8):
    """A spoked cart wheel in the YZ plane... turned to roll along Z (its axle along X)."""
    cx, cy, cz = centre
    torus(kit, p, (cx, cy, cz), radius - 0.015, 0.02, "nordic_iron", sides=6, segments=24, axis="x")
    torus(kit, p, (cx, cy, cz), radius - 0.045, 0.022, "nordic_oak", sides=6, segments=20, axis="x")
    lathe(kit, p, [(0.0, -width / 2), (0.05, -width / 2), (0.05, width / 2), (0.0, width / 2)], "nordic_oak", sides=10,
          matrix=Matrix.Translation(v3(cx, cy, cz)) @ Matrix.Rotation(math.pi / 2, 4, "Z"))
    for k in range(spokes):
        a = 2 * math.pi * k / spokes
        tube(kit, p, [(cx, cy + math.sin(a) * 0.05, cz + math.cos(a) * 0.05),
                      (cx, cy + math.sin(a) * (radius - 0.06), cz + math.cos(a) * (radius - 0.06))], 0.011, "nordic_oak", sides=5)


def handcart(kit: Kit):
    """A small two-wheeled handcart of oak and iron, its handles to -Z, resting on its stand."""
    p = "Handcart"
    radius = 0.28
    tilt = Matrix.Translation(v3(0, radius, 0.25)) @ Matrix.Rotation(0.09, 4, "X") @ Matrix.Translation(v3(0, 0, -0.25))
    bed = PropKit("bed")
    for k in range(6):
        x = -0.32 + k * 0.108
        bed.box("Bed", (x, 0.0, -0.5), (x + 0.1, 0.025, 0.5), "nordic_oak", bevel=0.003, segments=1, floor_run="z")
    for x in (-0.34, 0.34):
        bed.box("Bed", (x - 0.02, -0.06, -1.05), (x + 0.02, 0.0, 0.5), "nordic_oak", bevel=0.004, segments=1, floor_run="z")
        bed.box("Bed", (x - 0.012, 0.025, -0.5), (x + 0.012, 0.2, 0.5), "nordic_oak", bevel=0.003, segments=1, floor_run="z")
    for z in (-0.5, 0.488):
        bed.box("Bed", (-0.34, 0.025, z), (0.34, 0.2, z + 0.012), "nordic_oak", bevel=0.003, segments=1)
    for x in (-0.34, 0.34):
        bed.box("Bed", (x - 0.018, -0.36, -0.62), (x + 0.018, -0.06, -0.58), "nordic_iron", bevel=0.003, segments=1)
        tube(bed, "Bed", [(x, -0.06, -1.05), (x, -0.04, -1.12)], 0.02, "nordic_leather", sides=6)
    merge_into(kit, p, bed, tilt)
    for x in (-0.42, 0.42):
        wheel(kit, p, (x, radius, 0.12), radius, 0.08)
    tube(kit, p, [(-0.47, radius, 0.12), (0.47, radius, 0.12)], 0.015, "nordic_iron", sides=6)
    kit.collide((-0.48, 0.0, -1.1), (0.48, 0.6, 0.55))


def bench(kit: Kit):
    """A weathered bench: three thick silver-grey planks on black steel frames, 1.8 m."""
    p = "Bench"
    length, depth, top = 1.8, 0.42, 0.45
    for k in range(3):
        z = -depth / 2 + k * depth / 3 + 0.006
        kit.box(p, (-length / 2, top - 0.05, z), (length / 2, top, z + depth / 3 - 0.012), DECK, bevel=0.008, segments=1,
                floor_run="x", plank=kit.board_plank(z + depth / 6, depth / 3, DECK))
    for x in (-length / 2 + 0.22, length / 2 - 0.22):
        kit.box(p, (x - 0.025, 0.0, -depth / 2 + 0.03), (x + 0.025, top - 0.05, -depth / 2 + 0.07), STEEL, bevel=0.003, segments=1)
        kit.box(p, (x - 0.025, 0.0, depth / 2 - 0.07), (x + 0.025, top - 0.05, depth / 2 - 0.03), STEEL, bevel=0.003, segments=1)
        kit.box(p, (x - 0.025, top - 0.09, -depth / 2 + 0.03), (x + 0.025, top - 0.05, depth / 2 - 0.03), STEEL, bevel=0.003, segments=1)
        kit.box(p, (x - 0.025, 0.0, -depth / 2 + 0.03), (x + 0.025, 0.03, depth / 2 - 0.03), STEEL, bevel=0.003, segments=1)
    kit.collide((-length / 2, 0.0, -depth / 2), (length / 2, top, depth / 2))


def stepping_stone(kit: Kit, seed=1, size=(0.62, 0.17, 0.48)):
    """A flat granite stepping stone, its top about 0.1 m over its base (set it a little into the ground)."""
    stone(kit, "Stone", (0, 0, 0), size, seed=seed, detail=2, flat=0.5)


def rain_barrel(kit: Kit):
    """An oak rain barrel bound with iron hoops, a lid and a brass tap, 0.95 m high."""
    p = "RainBarrel"
    profile = [(0.0, 0.0), (0.26, 0.0), (0.275, 0.12), (0.305, 0.47), (0.275, 0.85), (0.265, 0.95), (0.25, 0.95),
               (0.25, 0.9), (0.0, 0.9)]
    lathe(kit, p, profile, "nordic_oak", sides=20)
    for y in (0.1, 0.3, 0.64, 0.84):
        r = 0.26 + 0.045 * math.sin(math.pi * min(1.0, y / 0.95)) + 0.006
        torus(kit, p, (0, y, 0), r, 0.009, "nordic_iron", sides=4, segments=20)
    lathe(kit, p, [(0.0, 0.0), (0.245, 0.0), (0.245, 0.03), (0.0, 0.03)], "nordic_oak", sides=20, matrix=at(0.02, 0.905, 0.0))
    tube(kit, p, [(0.0, 0.93, -0.06), (0.0, 0.97, 0.0), (0.0, 0.93, 0.06)], 0.01, "nordic_iron", sides=5)
    tube(kit, p, [(0.0, 0.16, -0.27), (0.0, 0.16, -0.36), (0.0, 0.12, -0.38)], 0.012, "nordic_brass", sides=6)
    kit.collide((-0.3, 0.0, -0.3), (0.3, 0.95, 0.3))


def cairn(kit: Kit, heights=(0.13, 0.11, 0.09, 0.08, 0.06), widths=(0.42, 0.34, 0.27, 0.21, 0.15), seed=5):
    """A cairn: flat stones stacked as a path marker."""
    rng = random.Random(seed)
    y = 0.0
    for k, (h, w) in enumerate(zip(heights, widths)):
        size = (w * rng.uniform(0.95, 1.12), h, w * rng.uniform(0.75, 0.92))
        stone(kit, "Cairn", (rng.uniform(-0.02, 0.02), y, rng.uniform(-0.02, 0.02)), size, seed=seed * 10 + k,
              detail=2, yaw=rng.uniform(0, math.pi), flat=0.4)
        y += h * 0.82
    kit.collide((-widths[0] / 2, 0.0, -widths[0] / 2), (widths[0] / 2, y, widths[0] / 2))


def cairn_small(kit: Kit):
    cairn(kit, heights=(0.11, 0.09, 0.07), widths=(0.34, 0.26, 0.17), seed=7)


def stove_flue(kit: Kit):
    """A sauna stove's black flue with a rain cap, for a roof: 1.3 m above its collar (the origin, on the roof)."""
    p = "Flue"
    lathe(kit, p, [(0.0, 0.0), (0.16, 0.0), (0.16, 0.05), (0.09, 0.07), (0.075, 0.09), (0.075, 1.25), (0.0, 1.25)],
          STEEL, sides=14)
    lathe(kit, p, [(0.0, 1.3), (0.18, 1.3), (0.0, 1.42)], STEEL, sides=14)
    for k in range(3):
        a = 2 * math.pi * k / 3
        tube(kit, p, [(math.cos(a) * 0.07, 1.22, math.sin(a) * 0.07), (math.cos(a) * 0.15, 1.31, math.sin(a) * 0.15)], 0.006, STEEL, sides=4)


MODELS = {
    "deck_chair": {"build": deck_chair, "group": "outdoor"},
    "lounge_sofa": {"build": lounge_sofa, "group": "outdoor"},
    "side_table": {"build": side_table, "group": "outdoor"},
    "low_table": {"build": low_table, "group": "outdoor"},
    "deck_lantern": {"build": deck_lantern, "group": "outdoor", "light": True},
    "door_lantern": {"build": door_lantern, "group": "outdoor", "light": True},
    "firewood_stack": {"build": firewood_stack, "group": "outdoor"},
    "planter": {"build": planter, "group": "outdoor"},
    "grass_pot": {"build": grass_pot, "group": "outdoor"},
    "rope_coil": {"build": rope_coil, "group": "outdoor"},
    "fish_crate": {"build": fish_crate, "group": "outdoor"},
    "creel": {"build": creel, "group": "outdoor"},
    "oars": {"build": oars, "group": "outdoor"},
    "canoe_rack": {"build": canoe_rack, "group": "outdoor"},
    "handcart": {"build": handcart, "group": "outdoor"},
    "bench": {"build": bench, "group": "outdoor"},
    "stepping_stone": {"build": stepping_stone, "group": "outdoor"},
    "rain_barrel": {"build": rain_barrel, "group": "outdoor"},
    "cairn": {"build": cairn, "group": "outdoor"},
    "cairn_small": {"build": cairn_small, "group": "outdoor"},
    "stove_flue": {"build": stove_flue, "group": "outdoor"},
}
