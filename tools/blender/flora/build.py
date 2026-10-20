"""Builds the Nordic flora: paints the foliage atlases and grows each tree and plant into a glTF binary.

  blender -b --factory-startup --python tools/blender/flora/build.py -- --out assets/nordic/flora [--only a,b]
      [--no-textures] [--splice mats,juniper]

--splice renders only the named cells of the plants atlas (herbs.CELLS: a builder's name without "cell_", or "mats")
into the atlas as it is, every other cell's pixels kept; with --only it then builds those models.

Usually run through tools/blender/flora/build.sh, which also renders the preview sheets. Prints one
`FLORA <name>: LOD0 n, LOD1 n, LOD2 n triangles, height h m` line per model and writes <out>/stats.json.
"""
import argparse
import json
import os
import sys
import time
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402

import geom  # noqa: E402
import plants  # noqa: E402
import textures  # noqa: E402
import trees  # noqa: E402

MODELS = {**trees.TREES, **plants.PLANTS}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export(tree, path: Path) -> list:
    materials = geom.materials()
    objects = []
    for index, lod in enumerate(tree.lods):
        if lod.triangles == 0:
            continue
        objects.append(lod.to_object(f"LOD{index}", materials))
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False, export_image_format="NONE", export_texcoords=True,
                              export_normals=True, export_tangents=True, export_materials="EXPORT",
                              export_extras=False, export_lights=False, export_cameras=False,
                              export_vertex_color="ACTIVE", export_attributes=False, export_animations=False)
    return objects


def main(argv):
    parser = argparse.ArgumentParser(prog="build.py")
    parser.add_argument("--out", default="assets/nordic/flora")
    parser.add_argument("--only", default="")
    parser.add_argument("--no-textures", action="store_true")
    parser.add_argument("--splice", default="")
    args = parser.parse_args(argv)
    out = Path(args.out)
    only = [n for n in args.only.split(",") if n]
    splice = [n for n in args.splice.split(",") if n]
    if splice:
        import herbs
        herbs.build_cells(out / "textures", splice)
        if not only:
            return 0
    unknown = [n for n in only if n not in MODELS and n not in textures.PAINTERS]
    if unknown:
        print(f"Unknown: {', '.join(unknown)}. Models: {', '.join(MODELS)}; atlases: {', '.join(textures.PAINTERS)}")
        return 2
    if not args.no_textures:
        atlases = [n for n in only if n in textures.PAINTERS] or (None if not only else [])
        if atlases is None or atlases:
            textures.build(out / "textures", atlases)
    stats_path = out / "stats.json"
    stats = json.loads(stats_path.read_text()) if stats_path.exists() else {}
    names = [n for n in only if n in MODELS] if only else list(MODELS)
    for name in names:
        started = time.time()
        reset()
        tree = MODELS[name]()
        export(tree, out / f"{name}.glb")
        s = tree.stats()
        s["atlas"] = tree.needles
        stats[name] = s
        lods = ", ".join(f"LOD{i} {n}" for i, n in enumerate(s["lods"]) if n)
        print(f"FLORA {name}: {lods} triangles, height {s['height']} m, spread {s['spread']} m "
              f"({time.time() - started:.1f} s)")
    ordered = {k: stats[k] for k in MODELS if k in stats}
    stats_path.write_text(json.dumps(ordered, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    code = main(argv)
    sys.stdout.flush()
    sys.exit(code)
