"""Builds the Nordic buildings and their parts into assets/nordic/buildings/*.glb, and optionally renders previews.

Run inside Blender, headless (tools/blender/build.sh finds Blender and passes the arguments through):

    blender --background --factory-startup --python tools/blender/build_nordic.py -- [names...] [--render] [--samples N]

    names       models to build (default: all of them; see MODELS below or --list)
    --render    also render each building's preview (docs/images/nordic/buildings/<name>.jpg, overcast light,
                from its reference image's angle) and one sheet of the smaller parts (props.jpg)
    --samples   Cycles samples for the previews (default 96)
    --list      print the model names and stop

Every model is a function of a fresh Kit (tools/blender/nordic_kit.py), so a build is reproducible: the same
script gives the same file. Prints each model's triangle count and bounds (in Godot space).
"""
from __future__ import annotations

import argparse
import importlib
import json
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import bpy  # noqa: E402

import nordic_kit  # noqa: E402

MODULES = ("nordic_lodge", "nordic_builders_hall", "nordic_correspondent_post", "nordic_genesis_cliff_house",
           "nordic_lab", "nordic_claude_code", "nordic_council_hall", "nordic_paths", "nordic_waterside", "nordic_grants")


def models() -> dict:
    found = {}
    for name in MODULES:
        if (HERE / f"{name}.py").exists():
            found.update(importlib.import_module(name).MODELS)
    return found


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make(name: str, model: dict) -> nordic_kit.Kit:
    kit = nordic_kit.Kit(name)
    model["build"](kit)
    kit.build()
    return kit


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="build_nordic.py")
    parser.add_argument("names", nargs="*")
    parser.add_argument("--render", action="store_true")
    parser.add_argument("--samples", type=int, default=96)
    parser.add_argument("--list", action="store_true")
    args = parser.parse_args(argv)
    available = models()
    if args.list:
        print("\n".join(available))
        return 0
    names = args.names or list(available)
    unknown = [n for n in names if n not in available]
    if unknown:
        print(f"Unknown model(s): {', '.join(unknown)}. Known: {', '.join(available)}")
        return 2
    import nordic_preview
    report = {}
    for name in names:
        started = time.time()
        reset()
        kit = make(name, available[name])
        stats = kit.stats()
        kit.export(nordic_kit.OUT / f"{name}.glb")
        report[name] = stats
        print(f"NORDIC {name}: {stats['triangles']} triangles, bounds {stats['min']} .. {stats['max']} "
              f"({time.time() - started:.1f}s)")
        preview = available[name].get("preview")
        if args.render and preview:
            path = nordic_preview.render(kit, preview, name, args.samples)
            print(f"NORDIC {name}: preview {path.relative_to(nordic_kit.ROOT)} ({path.stat().st_size // 1024} KB)")
    if args.render:
        sheet = [n for n in names if available[n].get("sheet")]
        if sheet:
            reset()
            kits = []
            for name in sheet:
                kit = make(name, available[name])
                kits.append((kit, available[name]["sheet"]))
            path = nordic_preview.render_sheet(kits, args.samples)
            print(f"NORDIC sheet: preview {path.relative_to(nordic_kit.ROOT)} ({path.stat().st_size // 1024} KB)")
    print("NORDIC report " + json.dumps({n: {"triangles": r["triangles"], "min": r["min"], "max": r["max"]}
                                         for n, r in report.items()}))
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    code = main(argv)
    sys.stdout.flush()
    if code:
        sys.exit(code)
