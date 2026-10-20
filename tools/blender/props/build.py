"""Builds the Nordic props into assets/nordic/props/*.glb (and their paper atlas), and optionally the props sheet.

Run inside Blender, headless (tools/blender/props/build.sh finds Blender and passes the arguments through):

    blender --background --factory-startup --python tools/blender/props/build.py -- [names...] [--no-atlas]
        [--sheet] [--samples N] [--list]

    names       props to build (default: all; --list prints them), or a group: outdoor, lodge, workshop, mail, library, home,
                studio, council
    --no-atlas  keep the painted atlas (assets/nordic/props/textures/atlas.jpg) as it is
    --sheet     also render the props sheet (docs/images/nordic/props/sheet.jpg)

Each prop is a function of a fresh kit (tools/blender/nordic_kit.py, with tools/blender/props/shapes.py), so a build
is reproducible: the same scripts give the same files. Prints `PROPS <name>: <triangles> triangles, bounds ...` per
prop and writes assets/nordic/props/stats.json.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))

import bmesh  # noqa: E402
import bpy  # noqa: E402

import antiquities  # noqa: E402
import atlas  # noqa: E402
import council  # noqa: E402
import eras  # noqa: E402
import home  # noqa: E402
import indoor  # noqa: E402
import nordic_kit  # noqa: E402
import outdoor  # noqa: E402
import shapes  # noqa: E402
import studio  # noqa: E402

OUT = nordic_kit.ROOT / "assets" / "nordic" / "props"
MODELS = {**outdoor.MODELS, **indoor.MODELS, **home.MODELS, **antiquities.MODELS, **studio.MODELS, **council.MODELS,
          **eras.MODELS}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


SHARP = math.radians(40.0)


def weighted_normals(obj):
    """Smooth shading with face-area weighted normals: edges sharper than 40 degrees stay sharp, so a box stays a
    box, while a rounded edge blends into the flat faces beside it (a flat face keeps its own normal right to its
    border, where plain smooth bevels would leave a dark seam). The exporter applies the modifier."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for edge in bm.edges:
        if len(edge.link_faces) != 2 or edge.calc_face_angle(math.pi) > SHARP:
            edge.smooth = False
    for face in bm.faces:
        face.smooth = True
    bm.to_mesh(obj.data)
    bm.free()
    modifier = obj.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
    modifier.mode = "FACE_AREA"
    modifier.weight = 50
    modifier.keep_sharp = True


def make(name: str) -> nordic_kit.Kit:
    kit = shapes.PropKit(name)
    MODELS[name]["build"](kit)
    kit.build()
    for obj in kit.objects:
        if obj.type == "MESH" and not obj.name.endswith("-colonly"):
            weighted_normals(obj)
    return kit


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="build.py")
    parser.add_argument("names", nargs="*")
    parser.add_argument("--no-atlas", action="store_true")
    parser.add_argument("--sheet", action="store_true")
    parser.add_argument("--samples", type=int, default=64)
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--panels", default="", help="sheet panels to render (indices, comma-separated): a quick look")
    args = parser.parse_args(argv)
    if args.list:
        for name, model in MODELS.items():
            print(f"{name}\t{model['group']}")
        return 0
    groups = {model["group"] for model in MODELS.values()}
    names = []
    for name in args.names or list(MODELS):
        if name in groups:
            names += [n for n, m in MODELS.items() if m["group"] == name]
        elif name in MODELS:
            names.append(name)
        else:
            print(f"Unknown prop {name}. Known: {', '.join(MODELS)}; groups: {', '.join(sorted(groups))}")
            return 2
    if not args.no_atlas:
        started = time.time()
        path = atlas.build(OUT / "textures")
        print(f"PROPS atlas: {path.relative_to(nordic_kit.ROOT)} ({time.time() - started:.1f}s)")
    stats_path = OUT / "stats.json"
    stats = json.loads(stats_path.read_text()) if stats_path.exists() else {}
    for name in names:
        started = time.time()
        reset()
        kit = make(name)
        s = kit.stats()
        kit.export(OUT / f"{name}.glb")
        colliders = sum(1 for obj in kit.objects if obj.name.endswith("-colonly"))
        markers = sorted(obj.name for obj in kit.objects if obj.type == "EMPTY")
        stats[name] = {"group": MODELS[name]["group"], "triangles": s["triangles"], "min": s["min"], "max": s["max"],
                       "collider": colliders > 0, "markers": markers}
        print(f"PROPS {name}: {s['triangles']} triangles, bounds {s['min']} .. {s['max']}"
              f"{', collider' if colliders else ''}{', ' + ', '.join(markers) if markers else ''} ({time.time() - started:.1f}s)")
    stats = {name: stats[name] for name in MODELS if name in stats}
    stats_path.write_text(json.dumps(stats, indent=1, sort_keys=False) + "\n", encoding="utf-8")
    if args.sheet:
        import sheet
        reset()
        panels = [int(k) for k in args.panels.split(",") if k != ""]
        for path in sheet.render(MODELS, make, args.samples, panels):
            print(f"PROPS sheet: {path}")
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    code = main(argv)
    sys.stdout.flush()
    if code:
        sys.exit(code)
