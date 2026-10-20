"""The Nordic world's loose rock (scripts/nordic/rocks.gd): granite boulders, glacial slabs and small stones, built as
granite breaks and as the ice left it, into assets/nordic/rocks/rocks.glb.

Run inside Blender, headless (tools/blender/rocks/build.sh finds Blender and passes the arguments through):

    blender --background --factory-startup --python tools/blender/rocks/rocks.py -- [--out DIR] [--sheet PNG]
            [--only 0,3] [--samples N] [--ao-samples N]

Each rock is the block its joints cut out of the bedrock, then what happened to it:
  - Joints. Granite breaks along three sets of joints at about right angles (two steep, one nearly level: the sheeting
    joints), so the block starts as a box of big clean planes, tilted a little each, with a few oblique fractures
    across its corners. Never a sphere cut by planes.
  - The ice. Its long axis (+X, Godot's and Blender's) lies along the way the ice moved (Layout.ICE): the stoss end
    (-X, up-ice) was ground smooth and round; the lee end (+X) was plucked, so it is steep and broken into steps along
    the sheeting joints.
  - Sheeting joints. Open partings run part of the way round it, level with the steps, where the next sheet starts.
  - Deep cracks. One or two joints cross it from its top, a V a few centimetres wide at the surface, closing far down.
  - Chipped arrises. Bites taken out of its edges: most of them planar (a corner broken off), some conchoidal scoops.
  - Weathering. A voxel remesh (the edges worn to a centimetre or so), a large, soft unevenness on its faces, then
    decimated to its triangle budget, its edges split where they turn sharply (flat facets, crisp arrises).
  - Its faces (DECISIONS 110). Before decimation the full-resolution rock is kept, remeshed finer (6.5 mm), its
    arrises polished a little, and given what its triangles cannot carry: a net of hairline joint cracks in patches and
    shallow pits where feldspar weathered out (weather()).
  - Maps. The decimated rock is unwrapped (smart projection) into its own cell of one atlas for every rock (cell()),
    and baked in Cycles from its full-resolution self: rocks_normal.jpg (tangent space, OpenGL) and rocks_ao.jpg (r
    ambient occlusion, g curvature, b cavity). The glb carries UVs and tangents; the rock shader draws the maps under
    the granite's tiled detail (shaders/nordic_rock.gdshader, `loose_rock`).
The rock is one piece (its cracks and partings never cut it through), about 1 m in radius like the meshes it replaces,
centred on its origin. Objects rock_00..rock_09 are boulders, rock_10..14 slabs, rock_15..18 small stones.
The same seed gives the same file. Prints each rock's triangle count and bounds.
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

ROOT = Path(__file__).resolve().parents[3]
BOULDERS, SLABS, STONES = 10, 5, 4
# Half its size in plan (the mean of its length and breadth, m) each kind is scaled to: as the meshes it replaced.
TARGET = {"boulder": 0.9, "slab": 1.15, "stone": 0.9}
# Triangles each kind is decimated to.
BUDGET = {"boulder": 2600, "slab": 1700, "stone": 220}
# The voxel remesh's size (m): the radius the edges are worn to.
VOXEL = {"boulder": 0.011, "slab": 0.01, "stone": 0.024}
# The weathered full-resolution rock's voxel size (m), which the maps are baked from.
FINE_VOXEL = {"boulder": 0.0075, "slab": 0.0075, "stone": 0.014}
# Ambient occlusion: how far it looks (m), and its samples.
AO_REACH = 0.32
# The atlas the maps are baked into (pixels a side), and the pixels kept clear round each cell.
ATLAS = 4096
MARGIN = 12


def kind_of(index: int) -> str:
    return "boulder" if index < BOULDERS else "slab" if index < BOULDERS + SLABS else "stone"


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def link(obj):
    bpy.context.scene.collection.objects.link(obj)
    return obj


def from_bmesh(bm: bmesh.types.BMesh, name: str):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    return link(bpy.data.objects.new(name, mesh))


def convex(planes, name: str, size: float = 8.0):
    """The convex block inside every plane (normal, offset): n . p <= offset."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=size)
    for normal, offset in planes:
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=normal * offset, plane_no=normal, clear_outer=True, dist=1e-6)
        bmesh.ops.holes_fill(bm, edges=bm.edges[:], sides=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return from_bmesh(bm, name)


def tilted(normal: Vector, rng: random.Random, degrees: float) -> Vector:
    """`normal` turned a random amount up to `degrees` about two axes square to it."""
    a = Vector((1, 0, 0)) if abs(normal.x) < 0.9 else Vector((0, 1, 0))
    u = normal.cross(a).normalized()
    v = normal.cross(u).normalized()
    turn = Matrix.Rotation(math.radians(rng.uniform(-degrees, degrees)), 3, u) @ \
        Matrix.Rotation(math.radians(rng.uniform(-degrees, degrees)), 3, v)
    return (turn @ normal).normalized()


def evaluated(obj):
    """Applies the object's modifiers (in the background, without operators)."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
    obj.modifiers.clear()
    old = obj.data
    obj.data = mesh
    bpy.data.meshes.remove(old)
    return obj


def boolean(obj, operand, operation: str):
    mod = obj.modifiers.new("cut", "BOOLEAN")
    mod.operation = operation
    if isinstance(operand, bpy.types.Collection):
        mod.operand_type = "COLLECTION"
        mod.collection = operand
    else:
        mod.object = operand
    mod.solver = "EXACT"
    evaluated(obj)


def box_cutter(name: str, low: Vector, high: Vector, turn: Matrix, pivot: Vector):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    centre = (low + high) * 0.5
    size = high - low
    for v in bm.verts:
        v.co = Vector((v.co.x * size.x, v.co.y * size.y, v.co.z * size.z)) + centre
        v.co = turn @ (v.co - pivot) + pivot
    return from_bmesh(bm, name)


def wedge_cutter(name: str, path: list[Vector], side: Vector, top: float, bottoms: list[float], widths: list[float]):
    """A V-shaped slot along `path` (points in plan, z ignored): `widths` across it at the top (z = top), closing to
    a hair at `bottoms`; a closed strip, its ends capped."""
    bm = bmesh.new()
    rings = []
    for k, p in enumerate(path):
        w = widths[k] * 0.5
        hair = 0.002
        ring = [bm.verts.new((p.x - side.x * w, p.y - side.y * w, top)), bm.verts.new((p.x + side.x * w, p.y + side.y * w, top)),
                bm.verts.new((p.x + side.x * hair, p.y + side.y * hair, bottoms[k])),
                bm.verts.new((p.x - side.x * hair, p.y - side.y * hair, bottoms[k]))]
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return from_bmesh(bm, name)


def blob_cutter(name: str, centre: Vector, radii: Vector, turn: Matrix, subdivisions: int = 2):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=1.0)
    for v in bm.verts:
        v.co = turn @ Vector((v.co.x * radii.x, v.co.y * radii.y, v.co.z * radii.z)) + centre
    return from_bmesh(bm, name)


def random_turn(rng: random.Random) -> Matrix:
    return (Matrix.Rotation(rng.uniform(0, math.tau), 3, "Z") @ Matrix.Rotation(rng.uniform(0, math.pi), 3, "X")
            @ Matrix.Rotation(rng.uniform(0, math.tau), 3, "Z"))


def sharp_edges(obj, angle: float):
    """Points along the block's sharp edges, each with the outward bisector of its two faces: [(point, out, length)]."""
    edges = []
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    for e in bm.edges:
        if len(e.link_faces) != 2:
            continue
        a, b = e.link_faces
        if a.normal.length < 1e-6 or b.normal.length < 1e-6 or a.normal.angle(b.normal) < math.radians(angle):
            continue
        edges.append((e.verts[0].co.copy(), e.verts[1].co.copy(), (a.normal + b.normal).normalized(), e.calc_length()))
    bm.free()
    return edges


def rock(index: int, rng: random.Random):
    kind = kind_of(index)
    name = f"rock_{index:02d}"
    # The block's half sizes along the ice (x), across it (y) and up (z).
    if kind == "boulder":
        r = Vector((rng.uniform(0.95, 1.2), rng.uniform(0.72, 0.95), rng.uniform(0.55, 0.78)))
    elif kind == "slab":
        r = Vector((rng.uniform(1.25, 1.55), rng.uniform(0.85, 1.12), rng.uniform(0.2, 0.3)))
    else:
        r = Vector((rng.uniform(0.9, 1.1), rng.uniform(0.7, 0.92), rng.uniform(0.5, 0.72)))
    # The joints: three sets at about right angles, each plane tilted a little, then oblique fractures across corners.
    planes = []
    # The joint sets turned together a little about the vertical, each plane on its own a little more.
    yaw = Matrix.Rotation(rng.uniform(-0.25, 0.25), 3, "Z")
    for axis, reach, spread in ((Vector((1, 0, 0)), r.x, 18), (Vector((-1, 0, 0)), r.x, 14), (Vector((0, 1, 0)), r.y, 17),
                                (Vector((0, -1, 0)), r.y, 17), (Vector((0, 0, 1)), r.z, 9), (Vector((0, 0, -1)), r.z, 10)):
        # The sides batter: weathering takes more off a block's upper edges, so it narrows upward.
        if axis.z == 0:
            axis = (axis + Vector((0, 0, rng.uniform(0.08, 0.4)))).normalized()
        planes.append((tilted(yaw @ axis, rng, spread), reach * rng.uniform(0.86, 1.0)))
    for k in range(rng.randint(3, 5) if kind != "stone" else rng.randint(4, 7)):
        corner = Vector((rng.choice((-1, 1)), rng.choice((-1, 1)), rng.choice((-0.6, 1, 1))))
        normal = tilted(Vector((corner.x / r.x, corner.y / r.y, corner.z / r.z)).normalized(), rng, 18)
        support = abs(normal.x) * r.x + abs(normal.y) * r.y + abs(normal.z) * r.z
        planes.append((normal, support * rng.uniform(0.66, 0.8)))
    # The stoss end (-x, up-ice) ground down by the ice: its top and side arrises taken off in broad facets, as the
    # ice abrades (no smooth dome).
    if kind != "stone":
        for k in range(rng.randint(3, 5)):
            normal = Vector((-1.0, rng.uniform(-0.9, 0.9), rng.uniform(0.5, 1.4))).normalized()
            normal = tilted(normal, rng, 8)
            support = abs(normal.x) * r.x + abs(normal.y) * r.y + abs(normal.z) * r.z
            planes.append((normal, support * rng.uniform(0.74, 0.86)))
    block = convex(planes, name)
    # Its far corners weathered off (spheroidal weathering starts at the corners): the block inside an ellipsoid a
    # little bigger than it, toward the lee end so the stoss end is the more worn.
    low = Vector([min(v.co[i] for v in block.data.vertices) for i in range(3)])
    high = Vector([max(v.co[i] for v in block.data.vertices) for i in range(3)])
    half = (high - low) * 0.5
    worn = blob_cutter(f"{name}_worn", (low + high) * 0.5 + Vector((half.x * 0.12, 0, -half.z * 0.2)),
                       Vector((half.x * rng.uniform(1.18, 1.3), half.y * rng.uniform(1.2, 1.32), half.z * rng.uniform(1.3, 1.45))),
                       Matrix.Identity(3), subdivisions=4)
    boolean(block, worn, "INTERSECT")
    bpy.data.objects.remove(worn)
    top = max(v.co.z for v in block.data.vertices)
    bottom = min(v.co.z for v in block.data.vertices)
    height = top - bottom
    dip = rng.uniform(-0.08, 0.08)
    # The lee end (+x) plucked: steps along the sheeting joints, each riser a broken face leaning back a little.
    joints = []
    steps = {"boulder": rng.randint(1, 2), "slab": rng.randint(0, 1), "stone": 0}[kind]
    for k in range(steps):
        z = top - height * (rng.uniform(0.14, 0.26) if k == 0 else rng.uniform(0.38, 0.5))
        x = r.x * (rng.uniform(0.3, 0.6) if k == 0 else rng.uniform(0.62, 0.8))
        if kind == "slab":
            z = bottom + height * rng.uniform(0.45, 0.6)
        joints.append(z)
        turn = (Matrix.Rotation(math.atan(dip), 3, "Y") @ Matrix.Rotation(rng.uniform(-0.45, 0.45), 3, "Z"))
        lean = Matrix.Rotation(-rng.uniform(0.12, 0.4), 3, "Y")
        step = box_cutter(f"{name}_step{k}", Vector((x, -4, z)), Vector((x + 6, 4, z + 6)), turn @ lean, Vector((x, 0, z)))
        boolean(block, step, "DIFFERENCE")
        bpy.data.objects.remove(step)
    # Its edges as they now are (the steps' too), for the chips.
    edges = sharp_edges(block, 28)
    cutters = bpy.data.collections.new(f"{name}_cutters")
    bpy.context.scene.collection.children.link(cutters)

    def keep(obj):
        bpy.context.scene.collection.objects.unlink(obj)
        cutters.objects.link(obj)
        obj.hide_render = True
        return obj

    # Sheeting joints: open partings part of the way round it, level with its steps (and one more lower down).
    partings = {"boulder": rng.choice((1, 1, 2)), "slab": 1, "stone": 0}[kind]
    for k in range(partings):
        z = joints[k] if k < len(joints) else bottom + height * rng.uniform(0.3, 0.55)
        thick = rng.uniform(0.022, 0.034) if kind != "slab" else rng.uniform(0.018, 0.026)
        deep = rng.uniform(0.04, 0.08)
        start = r.x * rng.uniform(-0.7, 0.0)
        slab = box_cutter(f"{name}_parting{k}", Vector((start, -4, z - thick * 0.5)), Vector((start + 8, 4, z + thick * 0.5)),
                          Matrix.Rotation(math.atan(dip), 3, "Y") @ Matrix.Rotation(rng.uniform(-0.4, 0.4), 3, "Z"), Vector((start, 0, z)))
        # Only its outer `deep` metres: the parting minus the block shrunk by that much.
        core = block.copy()
        core.data = block.data.copy()
        link(core)
        centre = sum((v.co for v in core.data.vertices), Vector()) / len(core.data.vertices)
        for v in core.data.vertices:
            d = v.co - centre
            v.co = centre + Vector((d.x * (1 - deep / r.x), d.y * (1 - deep / r.y), d.z * (1 - deep * 0.5 / max(r.z, 0.2))))
        boolean(slab, core, "DIFFERENCE")
        bpy.data.objects.remove(core)
        keep(slab)
    # Deep cracks: joints across it (mostly across the ice's way) from its top, a V closing far down.
    cracks = {"boulder": rng.choice((1, 1, 2)), "slab": rng.randint(1, 2), "stone": 0}[kind]
    for k in range(cracks):
        across = rng.random() < 0.75
        along = Vector((0, 1, 0)) if across else Vector((1, 0, 0))
        side = Vector((1, 0, 0)) if across else Vector((0, 1, 0))
        offset = rng.uniform(-0.45, 0.35) * (r.x if across else r.y)
        steps_n = 13
        path = []
        drift = rng.uniform(-0.25, 0.25)
        for i in range(steps_n):
            t = -1.0 + 2.0 * i / (steps_n - 1)
            s = t * 2.5
            jag = rng.uniform(-0.03, 0.03)
            p = along * s + side * (offset + drift * t * (r.y if across else r.x) + jag)
            path.append(p)
        depth = height * (rng.uniform(0.4, 0.7) if kind == "boulder" else rng.uniform(0.7, 0.85))
        bottoms = [top - depth + rng.uniform(-0.06, 0.06) * height for _ in path]
        widths = [rng.uniform(0.055, 0.095) * (1.0 if kind == "boulder" else 0.7) for _ in path]
        keep(wedge_cutter(f"{name}_crack{k}", path, side, top + 0.5, bottoms, widths))
    # Chipped arrises: bites out of its edges, most of them a corner broken off (planar), some conchoidal scoops.
    chips = {"boulder": rng.randint(12, 18), "slab": rng.randint(9, 14), "stone": rng.randint(3, 5)}[kind]
    total = sum(e[3] for e in edges)
    for k in range(chips):
        pick = rng.uniform(0, total)
        for a, b, out, length in edges:
            pick -= length
            if pick <= 0:
                break
        point = a.lerp(b, rng.uniform(0.1, 0.9))
        size = rng.uniform(0.05, 0.17) * (0.7 if kind == "slab" else 1.0)
        if rng.random() < 0.7:
            turn = random_turn(rng)
            centre = point + out * size * rng.uniform(0.25, 0.5)
            keep(box_cutter(f"{name}_chip{k}", centre - Vector((size, size * 0.8, size * 1.2)),
                            centre + Vector((size, size * 0.8, size * 1.2)), turn, centre))
        else:
            centre = point + out * size * rng.uniform(0.3, 0.55)
            flat = out.to_track_quat("Z", "Y").to_matrix()
            keep(blob_cutter(f"{name}_scoop{k}", centre, Vector((size * 1.3, size, size * rng.uniform(0.35, 0.55))), flat))
    if cutters.objects:
        boolean(block, cutters, "DIFFERENCE")
    for obj in list(cutters.objects):
        bpy.data.objects.remove(obj)
    bpy.data.collections.remove(cutters)
    # Worn: a voxel remesh (edges worn to about a voxel), one piece only, and a soft unevenness on its faces.
    remesh = block.modifiers.new("remesh", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = VOXEL[kind]
    remesh.adaptivity = 0.0
    evaluated(block)
    largest_piece(block)
    print(f"  {name}: remeshed to {len(block.data.polygons)} faces")
    texture = bpy.data.textures.new(f"{name}_uneven", "CLOUDS")
    texture.noise_scale = 0.6 if kind != "stone" else 0.5
    texture.noise_depth = 2
    texture.noise_basis = "BLENDER_ORIGINAL"
    displace = block.modifiers.new("uneven", "DISPLACE")
    displace.texture = texture
    displace.texture_coords = "LOCAL"
    displace.strength = 0.14 if kind != "stone" else 0.08
    displace.mid_level = 0.5
    fine = bpy.data.textures.new(f"{name}_grain", "CLOUDS")
    fine.noise_scale = 0.09
    fine.noise_depth = 1
    grain = block.modifiers.new("grain", "DISPLACE")
    grain.texture = fine
    grain.texture_coords = "LOCAL"
    grain.strength = 0.02 if kind != "stone" else 0.0
    grain.mid_level = 0.5
    evaluated(block)
    high = block.copy()
    high.data = block.data.copy()
    link(high)
    high.name = f"{name}_high"
    weather(high, kind, rng)
    # Decimated to its budget.
    faces = len(block.data.polygons)
    triangulate = block.modifiers.new("tri", "TRIANGULATE")
    decimate = block.modifiers.new("decimate", "DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.use_collapse_triangulate = True
    decimate.ratio = min(1.0, BUDGET[kind] / max(faces * 2, 1))
    evaluated(block)
    # Flat facets, crisp arrises.
    block.data.shade_smooth()
    block.data.set_sharp_from_angle(angle=math.radians(34))
    # The size the world's rocks were laid out for (rocks.gd's sizes): about 1 m across its plan's half-diagonal.
    low = Vector([min(v.co[i] for v in block.data.vertices) for i in range(3)])
    top = Vector([max(v.co[i] for v in block.data.vertices) for i in range(3)])
    centre = (low + top) * 0.5
    plan = ((top.x - low.x) + (top.y - low.y)) * 0.25
    scale = TARGET[kind] / plan
    for obj in (block, high):
        for v in obj.data.vertices:
            v.co = (v.co - centre) * scale
    return block, high


def largest_piece(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    seen = set()
    pieces = []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack = [v]
        piece = []
        seen.add(v.index)
        while stack:
            w = stack.pop()
            piece.append(w)
            for e in w.link_edges:
                o = e.other_vert(w)
                if o.index not in seen:
                    seen.add(o.index)
                    stack.append(o)
        pieces.append(piece)
    if len(pieces) > 1:
        pieces.sort(key=len, reverse=True)
        bmesh.ops.delete(bm, geom=[v for piece in pieces[1:] for v in piece], context="VERTS")
        bm.to_mesh(obj.data)
    bm.free()


def weather(high, kind: str, rng: random.Random):
    """The full-resolution rock, which the low one's maps are baked from, as the weather and the ice left its faces,
    finer than its triangles can carry: remeshed finer, its arrises polished round, a net of hairline joint cracks in
    patches (granite's microjoints: a warped voronoi's cell edges sunk a few millimetres) and shallow pits where the
    feldspar weathered out."""
    remesh = high.modifiers.new("fine", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = FINE_VOXEL[kind]
    remesh.adaptivity = 0.0
    started = time.time()
    evaluated(high)
    # (Stray voxel islands are harmless here: it is only what the maps are baked from.)
    smooth = high.modifiers.new("polish", "CORRECTIVE_SMOOTH")
    smooth.iterations = 4
    smooth.smooth_type = "LENGTH_WEIGHTED"
    smooth.use_only_smooth = True
    evaluated(high)
    seed = Vector((rng.uniform(-50, 50), rng.uniform(-50, 50), rng.uniform(-50, 50)))
    mesh = high.data
    scale = 0.5 if kind == "stone" else 1.0
    lift, through = Vector((7, 3, 1)), Vector((2, 9, 5))
    perlin, voronoi = noise.noise, noise.voronoi
    moved = []
    for v in mesh.vertices:
        p = v.co
        q = p + seed
        patch = perlin(q * 1.3) * 0.5 + 0.5
        if patch > 0.5:
            w = q * 4.0
            warp = Vector((perlin(w), perlin(w + lift), perlin(w + through)))
            dists, _ = voronoi(q * 3.2 + warp * 0.6, distance_metric="DISTANCE")
            crack = max(0.0, 1.0 - (dists[1] - dists[0]) / 0.05) ** 2 * smoothstep(0.5, 0.68, patch)
        else:
            crack = 0.0
        pit = max(0.0, perlin(q * 22.0) - 0.35) * 1.6
        moved.extend(p - v.normal * ((0.008 * crack + 0.0018 * pit) * scale))
    mesh.vertices.foreach_set("co", moved)
    mesh.update()
    print(f"  {high.name}: {len(mesh.vertices)} corners weathered, {time.time() - started:.1f} s")


def smoothstep(a: float, b: float, x: float) -> float:
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def cell(index: int) -> tuple[Vector, float]:
    """Rock `index`'s cell of the atlas (its lower corner in UV, and its size): a 4 x 4 grid, one cell per boulder and
    slab, the four stones sharing the last one 2 x 2."""
    if index < BOULDERS + SLABS:
        return Vector(((index % 4) * 0.25, (index // 4) * 0.25)), 0.25
    k = index - BOULDERS - SLABS
    return Vector((0.75 + (k % 2) * 0.125, 0.75 + (k // 2) * 0.125)), 0.125


def unwrap(obj, index: int):
    """Smart-projected UVs (islands split where the surface turns 40 degrees), fitted into the rock's atlas cell."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(40), island_margin=0.008, area_weight=0.0,
                             scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    corner, size = cell(index)
    inset = MARGIN / ATLAS
    span = size - 2 * inset
    for loop in obj.data.uv_layers.active.data:
        loop.uv = (corner.x + inset + loop.uv[0] * span, corner.y + inset + loop.uv[1] * span)


def bake(pairs, out: Path, samples: int, prefix: str = "rocks", reach: float = AO_REACH, spacing: float = 12.0,
         cage: float = 0.03, ray: float = 0.1):
    """Bakes every rock's maps from its weathered full-resolution self into the atlas: <prefix>_normal.jpg (tangent
    space, OpenGL: green up) and <prefix>_ao.jpg (r ambient occlusion within `reach`; g curvature, 0.5 flat, brighter
    on a convex arris and darker in a concave crack; b the cavity, deep in cracks and partings only). The rock kits
    (kits.py) bake the same way into maps of their own, each piece `spacing` metres from the next."""
    import numpy as np
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    world = bpy.data.worlds.new("bake")
    world.light_settings.distance = reach
    scene.world = world
    images = {}
    for key, colour in (("normal", (0.5, 0.5, 1.0, 1.0)), ("ao", (1.0, 1.0, 1.0, 1.0)), ("curve", (0.5, 0.5, 0.5, 1.0))):
        image = bpy.data.images.new(f"{prefix}_{key}", ATLAS, ATLAS, alpha=False)
        image.colorspace_settings.name = "Non-Color"
        image.generated_color = colour
        images[key] = image
    # Curvature as light: Cycles' pointiness of the weathered rock.
    curve = bpy.data.materials.new("curvature")
    curve.use_nodes = True
    nodes, links = curve.node_tree.nodes, curve.node_tree.links
    nodes.clear()
    geometry = nodes.new("ShaderNodeNewGeometry")
    ramp = nodes.new("ShaderNodeMapRange")
    ramp.inputs["From Min"].default_value = 0.42
    ramp.inputs["From Max"].default_value = 0.58
    emission = nodes.new("ShaderNodeEmission")
    output = nodes.new("ShaderNodeOutputMaterial")
    links.new(geometry.outputs["Pointiness"], ramp.inputs["Value"])
    links.new(ramp.outputs["Result"], emission.inputs["Color"])
    links.new(emission.outputs["Emission"], output.inputs["Surface"])
    target = bpy.data.materials.new("target")
    target.use_nodes = True
    image_node = target.node_tree.nodes.new("ShaderNodeTexImage")
    target.node_tree.nodes.active = image_node
    # Each rock alone in a place of its own, so none shades another; the low one only the bake's target.
    for k, (low, high) in enumerate(pairs):
        offset = Vector(((k % 5) * spacing, (k // 5) * spacing, 0.0))
        low.location = offset
        high.location = offset
        high.data.materials.clear()
        high.data.materials.append(curve)
        low.data.materials.clear()
        low.data.materials.append(target)
        low.visible_camera = low.visible_diffuse = low.visible_glossy = low.visible_shadow = False
    settings = scene.render.bake
    settings.use_selected_to_active = True
    settings.cage_extrusion = cage
    settings.max_ray_distance = ray
    settings.margin = MARGIN - 2
    settings.use_clear = False
    for key, kind, count in (("normal", "NORMAL", 2), ("ao", "AO", samples), ("curve", "EMIT", 1)):
        image_node.image = images[key]
        scene.cycles.samples = count
        started = time.time()
        for low, high in pairs:
            bpy.ops.object.select_all(action="DESELECT")
            high.select_set(True)
            low.select_set(True)
            bpy.context.view_layer.objects.active = low
            bpy.ops.object.bake(type=kind)
        print(f"BAKE {key}: {time.time() - started:.1f} s")
    size = ATLAS * ATLAS * 4
    ao = np.empty(size, dtype=np.float32)
    images["ao"].pixels.foreach_get(ao)
    bent = np.empty(size, dtype=np.float32)
    images["curve"].pixels.foreach_get(bent)
    ao = ao.reshape(-1, 4)[:, 0]
    bent = bent.reshape(-1, 4)[:, 0]
    packed = np.ones((ATLAS * ATLAS, 4), dtype=np.float32)
    packed[:, 0] = ao
    packed[:, 1] = bent
    packed[:, 2] = np.clip((0.8 - ao) * 2.5, 0, 1) * np.clip((0.56 - bent) * 4.0, 0, 1)
    combined = bpy.data.images.new(f"{prefix}_ao_packed", ATLAS, ATLAS, alpha=False)
    combined.colorspace_settings.name = "Non-Color"
    combined.pixels.foreach_set(packed.ravel())
    out.mkdir(parents=True, exist_ok=True)
    for image, name in ((images["normal"], f"{prefix}_normal.jpg"), (combined, f"{prefix}_ao.jpg")):
        image.filepath_raw = str(out / name)
        image.file_format = "JPEG"
        image.save(quality=95)
        print(f"MAP {out / name}")
    for low, high in pairs:
        low.location = Vector()
        low.visible_camera = low.visible_diffuse = low.visible_glossy = low.visible_shadow = True
        low.data.materials.clear()
        bpy.data.objects.remove(high)


def sheet(objects, path: Path, samples: int, maps: Path, prefix: str = "rocks", spacing: tuple = (2.7, 3.2), columns: int = 7,
          camera_spec: tuple = ((0.0, -13.0, 4.6), 72.0, 28.0), plane_z: float = -0.55):
    """A lineup of the rocks on a ground plane, in an overcast light, in a pale granite grey with their baked normals,
    occlusion and curvature (the arrises a little paler, the cracks dark), to judge the shapes and the bake."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.render.resolution_x, scene.render.resolution_y = 2400, 1200
    scene.view_settings.view_transform = "AgX"
    material = bpy.data.materials.new("clay")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    normal_image = nodes.new("ShaderNodeTexImage")
    normal_image.image = bpy.data.images.load(str(maps / f"{prefix}_normal.jpg"))
    normal_image.image.colorspace_settings.name = "Non-Color"
    normal_map = nodes.new("ShaderNodeNormalMap")
    links.new(normal_image.outputs["Color"], normal_map.inputs["Color"])
    links.new(normal_map.outputs["Normal"], bsdf.inputs["Normal"])
    ao_image = nodes.new("ShaderNodeTexImage")
    ao_image.image = bpy.data.images.load(str(maps / f"{prefix}_ao.jpg"))
    ao_image.image.colorspace_settings.name = "Non-Color"
    split = nodes.new("ShaderNodeSeparateColor")
    links.new(ao_image.outputs["Color"], split.inputs["Color"])
    # albedo = 0.3 * ao * (0.8 + 0.4 * curvature)
    a = nodes.new("ShaderNodeMath")
    a.operation = "MULTIPLY_ADD"
    a.inputs[1].default_value = 0.4
    a.inputs[2].default_value = 0.8
    links.new(split.outputs["Green"], a.inputs[0])
    b = nodes.new("ShaderNodeMath")
    b.operation = "MULTIPLY"
    links.new(split.outputs["Red"], b.inputs[0])
    links.new(a.outputs[0], b.inputs[1])
    c = nodes.new("ShaderNodeMath")
    c.operation = "MULTIPLY"
    c.inputs[1].default_value = 0.3
    links.new(b.outputs[0], c.inputs[0])
    links.new(c.outputs[0], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.7
    for k, obj in enumerate(objects):
        obj.data.materials.clear()
        obj.data.materials.append(material)
        row, col = divmod(k, columns)
        across = min(columns, len(objects) - row * columns)
        obj.location = Vector(((col - (across - 1) / 2) * spacing[0], row * spacing[1], 0.0))
    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, plane_z))
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.66, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
    scene.world = world
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 2.0
    sun.angle = math.radians(12)
    sun_obj = link(bpy.data.objects.new("sun", sun))
    sun_obj.rotation_euler = (math.radians(50), 0, math.radians(30))
    camera = bpy.data.cameras.new("camera")
    camera.lens = camera_spec[2]
    cam = link(bpy.data.objects.new("camera", camera))
    cam.location = camera_spec[0]
    cam.rotation_euler = (math.radians(camera_spec[1]), 0, 0)
    scene.camera = cam
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="rocks.py")
    parser.add_argument("--out", default=str(ROOT / "assets/nordic/rocks"))
    parser.add_argument("--sheet", default="")
    parser.add_argument("--samples", type=int, default=32)
    parser.add_argument("--ao-samples", type=int, default=48)
    parser.add_argument("--only", default="")
    args = parser.parse_args(argv)
    reset()
    only = {int(x) for x in args.only.split(",") if x}
    pairs = []
    for index in range(BOULDERS + SLABS + STONES):
        if only and index not in only:
            continue
        started = time.time()
        rng = random.Random(9100 + index * 37)
        obj, high = rock(index, rng)
        unwrap(obj, index)
        pairs.append((obj, high))
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        low = [min(v.co[i] for v in obj.data.vertices) for i in range(3)]
        top = [max(v.co[i] for v in obj.data.vertices) for i in range(3)]
        print(f"ROCK {obj.name} ({kind_of(index)}): {tris} triangles, {len(obj.data.vertices)} corners, "
              f"x {low[0]:.2f}..{top[0]:.2f} y {low[1]:.2f}..{top[1]:.2f} z {low[2]:.2f}..{top[2]:.2f}, "
              f"{time.time() - started:.1f} s")
    # A partial build (--only) bakes into the work folder, never over the committed maps.
    maps = Path(args.out) if not only else ROOT / "tools/blender/rocks/.build"
    bake(pairs, maps, args.ao_samples)
    objects = [low for low, _ in pairs]
    if not only:
        out = Path(args.out)
        out.mkdir(parents=True, exist_ok=True)
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(out / "rocks.glb"), export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=True, export_texcoords=True, export_normals=True,
                                  export_tangents=True, export_materials="NONE", export_extras=False,
                                  export_lights=False, export_cameras=False, export_vertex_color="NONE",
                                  export_attributes=False)
        print(f"ROCKS {out / 'rocks.glb'}")
    if args.sheet:
        sheet(objects, Path(args.sheet), args.samples, maps)
        print(f"SHEET {args.sheet}")
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
