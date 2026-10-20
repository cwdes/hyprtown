"""The Nordic world's rock kits (scripts/nordic/kits.gd): big pieces of the islands' bedrock, sculpted as glacial granite
and baked as the loose rocks are (rocks.py), laid over the height field at the shores and on the islands' backs so the
silhouette and the waterline are rock, not the field's 0.5 m grid (docs/research/materials_vegetation.md, section 4.3
and action 15; DECISIONS 117).

Run inside Blender, headless (tools/blender/rocks/build.sh --kits passes the arguments through):

    blender --background --factory-startup --python tools/blender/rocks/kits.py -- [--out DIR] [--sheet PNG]
            [--only 0,3] [--samples N] [--ao-samples N]

The kinds, each in its own frame: x along the way the ice moved (Layout.ICE: the stoss end -x, up-ice; the lee end +x),
z up, z = 0 the ground line (what is under it is buried in the field: each piece has a deep skirt, so it is never seen
to end), sized in metres as it stands:
  - Whalebacks (roches moutonnees), kit_00..04: low domes 6 to 9 m long, smooth and rising slowly on their stoss side,
    blunt and plucked on the lee side into steps along the sheeting joints; sheet layers in faint ledges on their
    flanks, a joint or two across them, chipped arrises on the lee.
  - Shelf slabs, kit_05..07: two or three exfoliation sheets stacked and stepping back, each a broken polygon half a
    metre or so thick, cracked across.
  - Cliff plates, kit_08..10: a steep jointed face 4.5 to 6.5 m wide, in two or three columns standing a little proud of
    each other, stepped back along its sheeting joints: for steep shores, the face (+x) toward the sea.
  - Scree aprons, kit_11..12: a fan of fallen blocks fused on a low ramp, high at its back (-x) and running out at its
    toe (+x): for the foot of a plucked lee face.
Each is voxel-remeshed (its arrises worn to a few centimetres), given a soft unevenness, and its full-resolution copy
weathered as the loose rocks' are (rocks.weather: hairline joint cracks in patches, pits) before it is decimated to its
budget and unwrapped into its own cell of one 4096 atlas (a 4 by 4 grid). Cycles bakes kits_normal.jpg and kits_ao.jpg
from the full-resolution copies (rocks.bake), beside kits.glb. The same seed gives the same file.
"""
from __future__ import annotations

import argparse
import math
import random
import sys
import time
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rocks as R  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
KINDS = ["whaleback"] * 5 + ["slab"] * 3 + ["plate"] * 3 + ["apron"] * 2
BUDGET = {"whaleback": 6000, "slab": 4500, "plate": 4500, "apron": 6500}
# The remesh (m): the radius the arrises are worn to; and the full-resolution copy's, which the maps are baked from.
VOXEL = 0.03
FINE_VOXEL = 0.015
# How deep the skirt under the ground line goes (m): a piece is never seen to end, whatever the ground does.
SKIRT = 3.0
ATLAS = 4096
MARGIN = 12


def smoothstep(a: float, b: float, x: float) -> float:
    return R.smoothstep(a, b, x)


def solid_from_grid(name: str, xs: tuple, ys: tuple, nx: int, ny: int, height, bottom: float):
    """A closed solid whose top is `height(x, y)` over the plan box xs x ys (nx by ny cells), its sides and floor at
    `bottom`."""
    bm = bmesh.new()
    verts = []
    for j in range(ny + 1):
        y = ys[0] + (ys[1] - ys[0]) * j / ny
        row = []
        for i in range(nx + 1):
            x = xs[0] + (xs[1] - xs[0]) * i / nx
            row.append(bm.verts.new((x, y, max(height(x, y), bottom + 0.05))))
        verts.append(row)
    for j in range(ny):
        for i in range(nx):
            bm.faces.new((verts[j][i], verts[j][i + 1], verts[j + 1][i + 1], verts[j + 1][i]))
    faces = bm.faces[:]
    extruded = bmesh.ops.extrude_face_region(bm, geom=faces)
    for v in [e for e in extruded["geom"] if isinstance(e, bmesh.types.BMVert)]:
        v.co.z = bottom
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return R.from_bmesh(bm, name)


def prism(bm, points: list, z0: float, z1: float, turn: Matrix = Matrix.Identity(3), pivot: Vector = Vector()):
    """A prism over the plan polygon `points` from z0 to z1, into `bm` (a shell of its own)."""
    bottom = [bm.verts.new(turn @ (Vector((p.x, p.y, z0)) - pivot) + pivot) for p in points]
    top = [bm.verts.new(turn @ (Vector((p.x, p.y, z1)) - pivot) + pivot) for p in points]
    bm.faces.new(list(reversed(bottom)))
    bm.faces.new(top)
    n = len(points)
    for k in range(n):
        bm.faces.new((bottom[k], bottom[(k + 1) % n], top[(k + 1) % n], top[k]))


def polygon(rng: random.Random, rx: float, ry: float, count: int, jitter: float) -> list:
    """A broken outline: `count` corners round an ellipse, each at its own reach."""
    angles = sorted(rng.uniform(0, math.tau) for _ in range(count))
    return [Vector((math.cos(a) * rx * rng.uniform(1.0 - jitter, 1.0), math.sin(a) * ry * rng.uniform(1.0 - jitter, 1.0), 0.0))
            for a in angles]


def remesh(obj, voxel: float):
    mod = obj.modifiers.new("remesh", "REMESH")
    mod.mode = "VOXEL"
    mod.voxel_size = voxel
    mod.adaptivity = 0.0
    R.evaluated(obj)
    R.largest_piece(obj)


def cut_all(obj, cutters: list):
    if not cutters:
        return
    collection = bpy.data.collections.new(f"{obj.name}_cutters")
    bpy.context.scene.collection.children.link(collection)
    for c in cutters:
        bpy.context.scene.collection.objects.unlink(c)
        collection.objects.link(c)
        c.hide_render = True
    R.boolean(obj, collection, "DIFFERENCE")
    for c in list(collection.objects):
        bpy.data.objects.remove(c)
    bpy.data.collections.remove(collection)


def cracks(name: str, rng: random.Random, count: int, span: tuple, top: float, depth: tuple, width: tuple,
           across: float = 0.75) -> list:
    """Joints from the top down: V slots a few centimetres wide, mostly across the ice's way (along y)."""
    made = []
    for k in range(count):
        along_y = rng.random() < across
        along = Vector((0, 1, 0)) if along_y else Vector((1, 0, 0))
        side = Vector((1, 0, 0)) if along_y else Vector((0, 1, 0))
        reach = span[1] if along_y else span[0]
        offset = rng.uniform(-0.55, 0.45) * (span[0] if along_y else span[1])
        drift = rng.uniform(-0.3, 0.3)
        path = []
        steps = 17
        for i in range(steps):
            t = -1.0 + 2.0 * i / (steps - 1)
            path.append(along * t * reach * 1.4 + side * (offset + drift * t + rng.uniform(-0.04, 0.04)))
        d = rng.uniform(*depth)
        made.append(R.wedge_cutter(f"{name}_crack{k}", path, side, top + 1.0,
                                   [top - d + rng.uniform(-0.1, 0.1) for _ in path],
                                   [rng.uniform(*width) for _ in path]))
    return made


def chips(name: str, obj, rng: random.Random, count: int, size: tuple, low: float = -0.2) -> list:
    """Bites out of its sharp arrises above `low`: corners broken off and a few conchoidal scoops."""
    edges = [e for e in R.sharp_edges(obj, 30) if max(e[0].z, e[1].z) > low]
    if not edges:
        return []
    total = sum(e[3] for e in edges)
    made = []
    for k in range(count):
        pick = rng.uniform(0, total)
        for a, b, out, length in edges:
            pick -= length
            if pick <= 0:
                break
        point = a.lerp(b, rng.uniform(0.1, 0.9))
        s = rng.uniform(*size)
        if rng.random() < 0.7:
            turn = R.random_turn(rng)
            centre = point + out * s * rng.uniform(0.25, 0.5)
            made.append(R.box_cutter(f"{name}_chip{k}", centre - Vector((s, s * 0.8, s * 1.1)),
                                     centre + Vector((s, s * 0.8, s * 1.1)), turn, centre))
        else:
            centre = point + out * s * rng.uniform(0.3, 0.55)
            flat = out.to_track_quat("Z", "Y").to_matrix()
            made.append(R.blob_cutter(f"{name}_scoop{k}", centre, Vector((s * 1.3, s, s * rng.uniform(0.35, 0.55))), flat))
    return made


def sheets(obj, rng: random.Random, layer: float, depth: float):
    """Exfoliation sheets on its flanks: faint ledges every `layer` metres up, each sheet's edge standing `depth` proud
    of the one above it (the flanks only: a face that looks up keeps its polish)."""
    seed = Vector((rng.uniform(-40, 40), rng.uniform(-40, 40), rng.uniform(-40, 40)))
    mesh = obj.data
    mesh.calc_loop_triangles()
    moved = []
    for v in mesh.vertices:
        p = v.co
        side = 1.0 - smoothstep(0.55, 0.85, abs(v.normal.z))
        if side <= 0.0 or p.z < -0.6:
            moved.extend(p)
            continue
        t = (p.z + noise.noise(p * 0.35 + seed) * layer * 0.6) / layer
        f = t - math.floor(t)
        step = smoothstep(0.62, 0.9, f)
        moved.extend(p - v.normal * depth * step * side)
    mesh.vertices.foreach_set("co", moved)
    mesh.update()


def unevenness(obj, scale: float, strength: float, grain: float):
    texture = bpy.data.textures.new(f"{obj.name}_uneven", "CLOUDS")
    texture.noise_scale = scale
    texture.noise_depth = 2
    mod = obj.modifiers.new("uneven", "DISPLACE")
    mod.texture = texture
    mod.texture_coords = "LOCAL"
    mod.strength = strength
    mod.mid_level = 0.5
    fine = bpy.data.textures.new(f"{obj.name}_grain", "CLOUDS")
    fine.noise_scale = 0.22
    fine.noise_depth = 1
    mod = obj.modifiers.new("grain", "DISPLACE")
    mod.texture = fine
    mod.texture_coords = "LOCAL"
    mod.strength = grain
    mod.mid_level = 0.5
    R.evaluated(obj)


# ---- the kinds -------------------------------------------------------------------------------------------------------

def whaleback(name: str, rng: random.Random):
    length = rng.uniform(6.5, 9.0)
    width = rng.uniform(3.4, 4.8)
    height = rng.uniform(1.4, 2.2)
    stoss_reach = length * rng.uniform(0.55, 0.62)
    lee_reach = length - stoss_reach
    blunt = rng.uniform(2.8, 3.6)
    seed = Vector((rng.uniform(-50, 50), rng.uniform(-50, 50), 0.0))

    def top(x: float, y: float) -> float:
        u = x / stoss_reach if x < 0 else x / lee_reach
        v = y / (width * 0.5)
        lee = smoothstep(-0.3, 0.3, u)
        p = 2.0 + (blunt - 2.0) * lee
        d = (abs(u) ** p + abs(v) ** p) ** (1.0 / p)
        d *= 1.0 + 0.07 * noise.noise(Vector((x * 0.25, y * 0.25, 0.0)) + seed)
        if d < 1.0:
            stoss_h = (1.0 - d * d) ** 0.75
            steep_h = (1.0 - d ** 4) ** 0.5
            return height * (stoss_h + (steep_h - stoss_h) * lee)
        return -SKIRT * smoothstep(1.0, 1.3, d)

    block = solid_from_grid(name, (-stoss_reach * 1.35, lee_reach * 1.35), (-width * 0.68, width * 0.68), 160, 90, top, -SKIRT)
    # The lee end plucked: a steep broken face, then a step or two along the sheeting joints above it.
    cutters = []
    lean = Matrix.Rotation(-rng.uniform(0.15, 0.35), 3, "Y") @ Matrix.Rotation(rng.uniform(-0.3, 0.3), 3, "Z")
    x = lee_reach * rng.uniform(0.62, 0.8)
    cutters.append(R.box_cutter(f"{name}_lee", Vector((x, -20, -0.3)), Vector((x + 30, 20, 30)), lean, Vector((x, 0, -0.3))))
    for k in range(rng.randint(1, 2)):
        z = height * (rng.uniform(0.55, 0.72) if k == 0 else rng.uniform(0.3, 0.45))
        x = lee_reach * (rng.uniform(0.05, 0.3) if k == 0 else rng.uniform(0.35, 0.55))
        turn = Matrix.Rotation(rng.uniform(-0.06, 0.06), 3, "Y") @ Matrix.Rotation(rng.uniform(-0.5, 0.5), 3, "Z")
        step_lean = Matrix.Rotation(-rng.uniform(0.1, 0.35), 3, "Y")
        cutters.append(R.box_cutter(f"{name}_step{k}", Vector((x, -20, z)), Vector((x + 30, 20, z + 30)), turn @ step_lean, Vector((x, 0, z))))
    cut_all(block, cutters)
    joints = cracks(name, rng, rng.randint(1, 3), (stoss_reach, width * 0.5), height, (0.5, 1.1), (0.04, 0.08))
    joints += chips(name, block, rng, rng.randint(8, 14), (0.08, 0.3))
    cut_all(block, joints)
    remesh(block, VOXEL)
    sheets(block, rng, rng.uniform(0.45, 0.7), 0.05)
    unevenness(block, 1.4, 0.22, 0.035)
    return block


def slab(name: str, rng: random.Random):
    rx = rng.uniform(3.0, 4.0)
    ry = rng.uniform(2.0, 2.7)
    bm = bmesh.new()
    z = -SKIRT
    layers = rng.randint(2, 3)
    shift = Vector((-rng.uniform(0.3, 0.7), rng.uniform(-0.3, 0.3), 0.0))
    for k in range(layers + 1):
        # The first sheet is the bedrock it rests in (its top a little over the ground line), the others stacked on it,
        # each smaller and set back toward the stoss end.
        thick = (SKIRT + rng.uniform(0.15, 0.4)) if k == 0 else rng.uniform(0.4, 0.7)
        shrink = [1.15, 0.86, 0.66, 0.5][k]
        points = [p * shrink + shift * k for p in polygon(rng, rx, ry, rng.randint(8, 11), 0.22)]
        tilt = Matrix.Rotation(math.radians(rng.uniform(-3, 3)), 3, "X") @ Matrix.Rotation(math.radians(rng.uniform(-3, 3)), 3, "Y")
        prism(bm, points, z - 0.03, z + thick, tilt, Vector((0, 0, z)))
        z += thick
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    block = R.from_bmesh(bm, name)
    remesh(block, VOXEL)
    top = max(v.co.z for v in block.data.vertices)
    cut = cracks(name, rng, rng.randint(1, 2), (rx, ry), top, (0.6, 1.4), (0.04, 0.07), across=0.6)
    cut += chips(name, block, rng, rng.randint(12, 18), (0.08, 0.26), low=-0.1)
    cut_all(block, cut)
    remesh(block, VOXEL)
    unevenness(block, 1.2, 0.12, 0.03)
    return block


def plate(name: str, rng: random.Random):
    width = rng.uniform(4.5, 6.5)
    tall = rng.uniform(2.4, 3.6)
    deep = rng.uniform(1.8, 2.6)
    bm = bmesh.new()
    columns = rng.randint(2, 3)
    edges = sorted(rng.uniform(-0.3, 0.3) * width / columns + (k / columns - 0.5) * width for k in range(1, columns))
    bounds = [-width * 0.5] + edges + [width * 0.5]
    tmp = []
    for k in range(columns):
        front = deep * 0.5 + rng.uniform(-0.35, 0.3)
        lean = math.radians(rng.uniform(8, 22))
        yaw = math.radians(rng.uniform(-7, 7))
        top_z = tall + rng.uniform(-0.7, 0.3)
        planes = [
            (Vector((math.cos(lean) * math.cos(yaw), math.sin(yaw), math.sin(lean))).normalized(), front),
            (Vector((-1, 0, 0)), deep),
            (R.tilted(Vector((0, -1, 0)), rng, 5), -bounds[k] + 0.01),
            (R.tilted(Vector((0, 1, 0)), rng, 5), bounds[k + 1] + 0.01),
            (R.tilted(Vector((0.15, 0, 1)).normalized(), rng, 12), top_z),
            # Its back top arris and its side arrises broken off too.
            (R.tilted(Vector((-0.7, 0, 1)).normalized(), rng, 8), (deep * 0.7 + top_z) / math.hypot(0.7, 1.0) - rng.uniform(0.2, 0.5)),
            (R.tilted(Vector((0.6, -0.8, 0)).normalized(), rng, 10), (front * 0.6 - bounds[k] * 0.8) - rng.uniform(0.1, 0.35)),
            (R.tilted(Vector((0.6, 0.8, 0)).normalized(), rng, 10), (front * 0.6 + bounds[k + 1] * 0.8) - rng.uniform(0.1, 0.35)),
            (Vector((0, 0, -1)), SKIRT),
            # The top's front arris broken back in a facet.
            (R.tilted(Vector((0.8, 0, 1)).normalized(), rng, 6), (front * 0.8 + top_z) / math.sqrt(1.64) - rng.uniform(0.15, 0.4)),
        ]
        piece = R.convex(planes, f"{name}_col{k}", size=30.0)
        tmp.append(piece)
        bm.from_mesh(piece.data)
    for piece in tmp:
        bpy.data.objects.remove(piece)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    block = R.from_bmesh(bm, name)
    remesh(block, VOXEL)
    # Weathered round: its outer corners taken off inside an ellipsoid a little bigger than it (no box's corners).
    low = Vector([min(v.co[i] for v in block.data.vertices) for i in range(3)])
    high = Vector([max(v.co[i] for v in block.data.vertices) for i in range(3)])
    half = (high - low) * 0.5
    worn = R.blob_cutter(f"{name}_worn", (low + high) * 0.5 + Vector((-half.x * 0.3, 0, -half.z * 0.35)),
                         Vector((half.x * 1.55, half.y * rng.uniform(1.12, 1.22), half.z * rng.uniform(1.25, 1.35))),
                         Matrix.Identity(3), subdivisions=4)
    R.boolean(block, worn, "INTERSECT")
    bpy.data.objects.remove(worn)
    # Stepped back along its sheeting joints: the face above each a few decimetres further in.
    cutters = []
    for k in range(rng.randint(1, 3)):
        z = rng.uniform(0.2, tall * 0.85)
        x = deep * 0.5 - rng.uniform(0.15, 0.4) - k * 0.1
        y0 = rng.uniform(-width * 0.7, 0.0)
        turn = Matrix.Rotation(rng.uniform(-0.05, 0.05), 3, "Y") @ Matrix.Rotation(rng.uniform(-0.15, 0.15), 3, "Z")
        cutters.append(R.box_cutter(f"{name}_ledge{k}", Vector((x, y0, z)), Vector((x + 10, y0 + rng.uniform(1.5, width), z + 10)), turn, Vector((x, 0, z))))
    cut_all(block, cutters)
    cut = cracks(name, rng, rng.randint(1, 2), (deep * 0.5, width * 0.5), tall, (0.8, 1.6), (0.04, 0.08), across=0.2)
    cut += chips(name, block, rng, rng.randint(12, 18), (0.1, 0.3))
    cut_all(block, cut)
    remesh(block, VOXEL)
    unevenness(block, 1.3, 0.16, 0.03)
    return block


def apron(name: str, rng: random.Random):
    back = -rng.uniform(2.4, 3.0)
    toe = rng.uniform(2.6, 3.2)
    rise = rng.uniform(1.1, 1.5)

    def ramp(x: float) -> float:
        return rise * (1.0 - (x - back) / (toe - back)) ** 1.3

    # The ramp the blocks lie on: a fan, narrower at its back.
    planes = [
        (Vector((-1, 0, 0)), -back),
        (Vector((1, 0, 0)), toe),
        (Vector((0.18, 1, 0)).normalized(), 2.4),
        (Vector((0.18, -1, 0)).normalized(), 2.4),
        # Its top: through (back, rise) and (toe, 0).
        (Vector((rise, 0, toe - back)).normalized(), rise * toe / math.hypot(rise, toe - back)),
        (Vector((0, 0, -1)), SKIRT),
    ]
    base = R.convex(planes, f"{name}_base", size=30.0)
    bm = bmesh.new()
    bm.from_mesh(base.data)
    bpy.data.objects.remove(base)
    count = rng.randint(52, 64)
    for k in range(count):
        s = 0.18 + 0.8 * rng.random() ** 2.4
        x = rng.uniform(back + 0.3, toe - 0.2)
        span = 2.4 * (0.62 + 0.38 * (x - back) / (toe - back))
        y = rng.uniform(-span, span) * 0.85
        z = ramp(x) + s * rng.uniform(-0.25, 0.15)
        r = Vector((s * rng.uniform(0.9, 1.3), s * rng.uniform(0.7, 1.0), s * rng.uniform(0.45, 0.75)))
        planes = []
        for axis, reach in ((Vector((1, 0, 0)), r.x), (Vector((-1, 0, 0)), r.x), (Vector((0, 1, 0)), r.y),
                            (Vector((0, -1, 0)), r.y), (Vector((0, 0, 1)), r.z), (Vector((0, 0, -1)), r.z)):
            planes.append((R.tilted(axis, rng, 16), reach * rng.uniform(0.85, 1.0)))
        for c in range(3):
            corner = Vector((rng.choice((-1, 1)), rng.choice((-1, 1)), rng.choice((-1, 1))))
            normal = R.tilted(Vector((corner.x / r.x, corner.y / r.y, corner.z / r.z)).normalized(), rng, 18)
            planes.append((normal, (abs(normal.x) * r.x + abs(normal.y) * r.y + abs(normal.z) * r.z) * rng.uniform(0.68, 0.82)))
        piece = R.convex(planes, f"{name}_block{k}", size=4.0)
        turn = Matrix.Rotation(rng.uniform(0, math.tau), 3, "Z") @ Matrix.Rotation(rng.uniform(-0.4, 0.4), 3, "X")
        piece.data.transform(Matrix.Translation(Vector((x, y, z))) @ turn.to_4x4())
        bm.from_mesh(piece.data)
        bpy.data.objects.remove(piece)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    block = R.from_bmesh(bm, name)
    remesh(block, VOXEL)
    unevenness(block, 0.9, 0.06, 0.02)
    return block


BUILDERS = {"whaleback": whaleback, "slab": slab, "plate": plate, "apron": apron}


def kit(index: int, rng: random.Random):
    kind = KINDS[index]
    name = f"kit_{index:02d}"
    block = BUILDERS[kind](name, rng)
    print(f"  {name}: remeshed to {len(block.data.polygons)} faces")
    high = block.copy()
    high.data = block.data.copy()
    R.link(high)
    high.name = f"{name}_high"
    R.FINE_VOXEL["kit"] = FINE_VOXEL
    R.weather(high, "kit", rng)
    faces = len(block.data.polygons)
    block.modifiers.new("tri", "TRIANGULATE")
    decimate = block.modifiers.new("decimate", "DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.use_collapse_triangulate = True
    decimate.ratio = min(1.0, BUDGET[kind] / max(faces * 2, 1))
    R.evaluated(block)
    # Its floor is never seen (the skirt's foot is always deep in the field): left open, so no atlas goes to it.
    bm = bmesh.new()
    bm.from_mesh(block.data)
    floor = [f for f in bm.faces if all(v.co.z < -SKIRT + 0.15 for v in f.verts)]
    bmesh.ops.delete(bm, geom=floor, context="FACES")
    bm.to_mesh(block.data)
    bm.free()
    block.data.shade_smooth()
    block.data.set_sharp_from_angle(angle=math.radians(38))
    return block, high


def unwrap(obj, index: int):
    """Smart-projected UVs, fitted into the kit's cell of the atlas (a 4 by 4 grid)."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(48), island_margin=0.006, area_weight=0.0, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    corner = Vector(((index % 4) * 0.25, (index // 4) * 0.25))
    inset = MARGIN / ATLAS
    span = 0.25 - 2 * inset
    for loop in obj.data.uv_layers.active.data:
        loop.uv = (corner.x + inset + loop.uv[0] * span, corner.y + inset + loop.uv[1] * span)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="kits.py")
    parser.add_argument("--out", default=str(ROOT / "assets/nordic/rocks"))
    parser.add_argument("--sheet", default="")
    parser.add_argument("--samples", type=int, default=32)
    parser.add_argument("--ao-samples", type=int, default=48)
    parser.add_argument("--only", default="")
    args = parser.parse_args(argv)
    R.reset()
    R.ATLAS = ATLAS
    only = {int(x) for x in args.only.split(",") if x}
    pairs = []
    for index in range(len(KINDS)):
        if only and index not in only:
            continue
        started = time.time()
        rng = random.Random(5300 + index * 53)
        obj, high = kit(index, rng)
        unwrap(obj, index)
        pairs.append((obj, high))
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        low = [min(v.co[i] for v in obj.data.vertices) for i in range(3)]
        top = [max(v.co[i] for v in obj.data.vertices) for i in range(3)]
        print(f"KIT {obj.name} ({KINDS[index]}): {tris} triangles, {len(obj.data.vertices)} corners, "
              f"x {low[0]:.2f}..{top[0]:.2f} y {low[1]:.2f}..{top[1]:.2f} z {low[2]:.2f}..{top[2]:.2f}, "
              f"{time.time() - started:.1f} s")
    maps = Path(args.out) if not only else ROOT / "tools/blender/rocks/.build"
    R.bake(pairs, maps, args.ao_samples, prefix="kits", reach=0.6, spacing=24.0, cage=0.06, ray=0.2)
    objects = [low for low, _ in pairs]
    if not only:
        out = Path(args.out)
        out.mkdir(parents=True, exist_ok=True)
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(out / "kits.glb"), export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=True, export_texcoords=True, export_normals=True,
                                  export_tangents=True, export_materials="NONE", export_extras=False,
                                  export_lights=False, export_cameras=False, export_vertex_color="NONE",
                                  export_attributes=False)
        print(f"KITS {out / 'kits.glb'}")
    if args.sheet:
        R.sheet(objects, Path(args.sheet), args.samples, maps, prefix="kits", spacing=(10.5, 11.0), columns=5,
                camera_spec=((0.0, -46.0, 17.0), 70.0, 30.0), plane_z=0.0)
        print(f"SHEET {args.sheet}")
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
