"""The fjord wall's sculpted gneiss (scripts/nordic/cliff_rock.gd; DECISIONS 131): masses of the wall's own banded rock,
laid into the face beside the cliff stair and Genesis' ledge so the faces seen from a step away are real geometry, not
the wall's half-metre grid. Built and baked as the rock kits are (kits.py, rocks.py): each a stack of foliation layers
cut by cross joints, voxel-remeshed, weathered round, cracked and chipped, its full-resolution copy weathered finer, then
decimated, unwrapped into its own cell of one atlas and baked into cliff_normal.jpg and cliff_ao.jpg beside cliff.glb.

Run inside Blender, headless (tools/blender/rocks/build.sh --cliff passes the arguments through):

    blender --background --factory-startup --python tools/blender/rocks/cliff.py -- [--out DIR] [--sheet PNG]
            [--only 0,3] [--samples N] [--ao-samples N]

Each piece in its own frame: x out of the face (+x toward the fjord), y along the face, z up; its back (x < 0) is
buried in the wall, so it is never seen to end. The layers dip a little along the face (the wall's foliation,
nordic_cliff.gdshader), each standing out or set back from the one under it, so the face steps in ledges with
overhangs over them; two or three columns between the cross joints. The same seed gives the same file.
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
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kits as K  # noqa: E402
import rocks as R  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
# Six pieces: two broad and low, two tall and narrow, two large.
SIZES = [(6.5, 3.6), (7.5, 4.2), (3.8, 6.0), (4.4, 6.8), (7.0, 6.5), (8.0, 5.4)]
BUDGET = 5200
# How far the back is buried (m): a piece's back never shows, wherever the face behind it is.
BACK = 3.0
ATLAS = 4096
GRID = 3
MARGIN = 12


def wall(name: str, rng: random.Random, width: float, tall: float):
    """A mass of layered gneiss `width` along the face and `tall` up it, standing about a metre proud of the face."""
    dip = math.radians(rng.uniform(8.0, 20.0)) * (1 if rng.random() < 0.5 else -1)
    up = Vector((0.0, -math.sin(dip), math.cos(dip)))
    # The layers' levels along `up`, a few tenths to a metre and a half thick.
    levels = [-0.4]
    while levels[-1] < tall + 0.4:
        levels.append(levels[-1] + rng.uniform(0.35, 1.5))
    columns = rng.randint(2, 3)
    edges = sorted(rng.uniform(-0.3, 0.3) * width / columns + (k / columns - 0.5) * width for k in range(1, columns))
    bounds = [-width * 0.5] + edges + [width * 0.5]
    bm = bmesh.new()
    tmp = []
    for c in range(columns):
        lean = math.radians(rng.uniform(-6.0, 14.0))
        column_front = rng.uniform(0.6, 1.1)
        for i in range(len(levels) - 1):
            # Each layer stands out or back from the one under it: a ledge, or an overhang over it.
            front = column_front + rng.uniform(-0.45, 0.35)
            face = R.tilted(Vector((math.cos(lean), 0.0, math.sin(lean))).normalized(), rng, 6)
            planes = [
                (face, front),
                (Vector((-1, 0, 0)), BACK),
                (R.tilted(Vector((0, -1, 0)), rng, 6), -bounds[c] + 0.01),
                (R.tilted(Vector((0, 1, 0)), rng, 6), bounds[c + 1] + 0.01),
                (R.tilted(up, rng, 3), levels[i + 1] + 0.005),
                (R.tilted(-up, rng, 3), -levels[i] + 0.005),
                # The layer's front arrises broken back in facets.
                (R.tilted((face + up * 0.8).normalized(), rng, 8), (front + levels[i + 1] * 0.8) / (face + up * 0.8).length - rng.uniform(0.06, 0.25)),
                (R.tilted((face - up * 0.7).normalized(), rng, 8), (front - levels[i] * 0.7) / (face - up * 0.7).length - rng.uniform(0.04, 0.2)),
            ]
            piece = R.convex(planes, f"{name}_c{c}l{i}", size=40.0)
            tmp.append(piece)
            bm.from_mesh(piece.data)
    for piece in tmp:
        bpy.data.objects.remove(piece)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    block = R.from_bmesh(bm, name)
    K.remesh(block, K.VOXEL)
    # Its outline weathered round in the face's plane (no rectangle shows where it meets the wall); its back left whole.
    worn = R.blob_cutter(f"{name}_worn", Vector((-BACK * 0.4, 0.0, tall * 0.5)),
                         Vector((BACK * 3.0, width * rng.uniform(0.55, 0.62), tall * rng.uniform(0.6, 0.68))),
                         Matrix.Rotation(rng.uniform(-0.25, 0.25), 3, "X"), subdivisions=4)
    R.boolean(block, worn, "INTERSECT")
    bpy.data.objects.remove(worn)
    # A cross joint or two opened down its face, and its arrises chipped.
    cut = K.cracks(name, rng, rng.randint(1, 2), (1.2, width * 0.5), tall, (0.6, 1.4), (0.03, 0.07), across=0.0)
    cut += K.chips(name, block, rng, rng.randint(14, 22), (0.08, 0.28), low=-10.0)
    K.cut_all(block, cut)
    K.remesh(block, K.VOXEL)
    K.unevenness(block, 1.6, 0.12, 0.025)
    return block


def piece(index: int, rng: random.Random):
    name = f"cliff_{index:02d}"
    width, tall = SIZES[index]
    block = wall(name, rng, width, tall)
    print(f"  {name}: remeshed to {len(block.data.polygons)} faces")
    high = block.copy()
    high.data = block.data.copy()
    R.link(high)
    high.name = f"{name}_high"
    R.FINE_VOXEL["kit"] = K.FINE_VOXEL
    R.weather(high, "kit", rng)
    faces = len(block.data.polygons)
    block.modifiers.new("tri", "TRIANGULATE")
    decimate = block.modifiers.new("decimate", "DECIMATE")
    decimate.decimate_type = "COLLAPSE"
    decimate.use_collapse_triangulate = True
    decimate.ratio = min(1.0, BUDGET / max(faces * 2, 1))
    R.evaluated(block)
    # Its back is never seen (buried in the wall): left open, so no atlas goes to it.
    bm = bmesh.new()
    bm.from_mesh(block.data)
    back = [f for f in bm.faces if all(v.co.x < -BACK + 0.2 for v in f.verts)]
    bmesh.ops.delete(bm, geom=back, context="FACES")
    bm.to_mesh(block.data)
    bm.free()
    block.data.shade_smooth()
    block.data.set_sharp_from_angle(angle=math.radians(38))
    return block, high


def unwrap(obj, index: int):
    """Smart-projected UVs, fitted into the piece's cell of the atlas (a GRID by GRID grid)."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(48), island_margin=0.006, area_weight=0.0, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    size = 1.0 / GRID
    corner = Vector(((index % GRID) * size, (index // GRID) * size))
    inset = MARGIN / ATLAS
    span = size - 2 * inset
    for loop in obj.data.uv_layers.active.data:
        loop.uv = (corner.x + inset + loop.uv[0] * span, corner.y + inset + loop.uv[1] * span)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="cliff.py")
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
    for index in range(len(SIZES)):
        if only and index not in only:
            continue
        started = time.time()
        rng = random.Random(7100 + index * 61)
        obj, high = piece(index, rng)
        unwrap(obj, index)
        pairs.append((obj, high))
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        low = [min(v.co[i] for v in obj.data.vertices) for i in range(3)]
        top = [max(v.co[i] for v in obj.data.vertices) for i in range(3)]
        print(f"KIT {obj.name}: {tris} triangles, {len(obj.data.vertices)} corners, "
              f"x {low[0]:.2f}..{top[0]:.2f} y {low[1]:.2f}..{top[1]:.2f} z {low[2]:.2f}..{top[2]:.2f}, "
              f"{time.time() - started:.1f} s")
    maps = Path(args.out) if not only else ROOT / "tools/blender/rocks/.build"
    R.bake(pairs, maps, args.ao_samples, prefix="cliff", reach=0.6, spacing=24.0, cage=0.06, ray=0.2)
    objects = [low for low, _ in pairs]
    if not only:
        out = Path(args.out)
        out.mkdir(parents=True, exist_ok=True)
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(out / "cliff.glb"), export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=True, export_texcoords=True, export_normals=True,
                                  export_tangents=True, export_materials="NONE", export_extras=False,
                                  export_lights=False, export_cameras=False, export_vertex_color="NONE",
                                  export_attributes=False)
        print(f"KITS {out / 'cliff.glb'}")
    if args.sheet:
        R.sheet(objects, Path(args.sheet), args.samples, maps, prefix="cliff", spacing=(10.5, 11.0), columns=3,
                camera_spec=((0.0, -40.0, 12.0), 70.0, 30.0), plane_z=0.0)
        print(f"SHEET {args.sheet}")
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
