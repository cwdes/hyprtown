"""Builds the Mason's buildings (tools/blender/mason/<name>.py) into assets/nordic/mason/<model>.glb, inside the sandbox.

DECISIONS 187. The Mason writes Blender scripts; Blender Python is arbitrary code, so they run only where the Agora
server runs them: in the sandbox (sidecar/agora_sidecar/blender.py, sandbox_linux.command): no network, no home folder,
no other programs, writes only to the task's private copy. Never run this, or a script under tools/blender/mason/, by
hand or from tools/blender/build.sh (which builds only the owner's own models); to rebuild one yourself, use
tools/blender/mason.sh, which runs it in the same sandbox. It refuses to start unless the sandbox started it.

    blender --background --factory-startup --python-exit-code 1 --python tools/blender/mason_build.py -- \
        <name> [--preview=<folder>] [--samples=N]

    name        tools/blender/mason/<name>.py: a module with MODELS = {"<model>": {"build": fn(kit), "preview": {...}}},
                each <model> a lower-case name, written to assets/nordic/mason/<model>.glb
    --preview   also render each model's preview (nordic_preview.py: Cycles, overcast, its "preview" camera) as
                <folder>/<model>.jpg

Prints, for each model, "MASON <model>: <triangles> triangles, bounds <min> .. <max>" and finally
"MASON report {json}"; any failure prints "MASON ERROR <why>" and exits 1.
"""
from __future__ import annotations

import importlib.util
import json
import os
import re
import sys
import time
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

sys.dont_write_bytecode = True  # nothing written beside the scripts (the copy is checked file by file)

import bpy  # noqa: E402

import nordic_kit  # noqa: E402

SCRIPTS = HERE / "mason"
OUT = nordic_kit.ROOT / "assets" / "nordic" / "mason"
NAME = re.compile(r"^[a-z][a-z0-9_]{0,47}$")
# Set only by the Agora server's sandboxed run (blender.py); a run by hand stops here.
SANDBOX_FLAG = "AGORA_BLENDER_SANDBOX"


def fail(why: str) -> int:
    print(f"MASON ERROR {why}")
    return 1


def main(argv: list[str]) -> int:
    if os.environ.get(SANDBOX_FLAG) != "1":
        return fail("the Mason's Blender scripts run only in the Hyprtown sandbox: use tools/blender/mason.sh "
                    "(DECISIONS 187)")
    names = [arg for arg in argv if not arg.startswith("--")]
    options = dict(arg[2:].split("=", 1) for arg in argv if arg.startswith("--") and "=" in arg)
    if len(names) != 1 or not NAME.match(names[0]):
        return fail("name one script, tools/blender/mason/<name>.py, by its lower-case name")
    path = SCRIPTS / f"{names[0]}.py"
    if not path.is_file():
        return fail(f"there is no tools/blender/mason/{names[0]}.py")
    spec = importlib.util.spec_from_file_location(f"mason_{names[0]}", path)
    module = importlib.util.module_from_spec(spec)
    try:
        spec.loader.exec_module(module)
    except Exception:
        traceback.print_exc()
        return fail(f"tools/blender/mason/{names[0]}.py did not load (its traceback is above)")
    models = getattr(module, "MODELS", None)
    if not isinstance(models, dict) or not models:
        return fail(f"tools/blender/mason/{names[0]}.py has no MODELS = {{'<model>': {{'build': fn}}}}")
    report = {}
    for model, entry in models.items():
        if not isinstance(model, str) or not NAME.match(model) or not callable((entry or {}).get("build")):
            return fail(f"MODELS[{model!r}] must be a lower-case name with a 'build' function")
        started = time.time()
        bpy.ops.wm.read_factory_settings(use_empty=True)
        kit = nordic_kit.Kit(model)
        try:
            entry["build"](kit)
            kit.build()
        except Exception:
            traceback.print_exc()
            return fail(f"{model}'s build failed (its traceback is above)")
        stats = kit.stats()
        if not stats["triangles"]:
            return fail(f"{model} has no visible geometry")
        kit.export(OUT / f"{model}.glb")
        report[model] = {"triangles": stats["triangles"], "min": stats["min"], "max": stats["max"]}
        print(f"MASON {model}: {stats['triangles']} triangles, bounds {stats['min']} .. {stats['max']} "
              f"({time.time() - started:.1f}s)")
        preview = entry.get("preview")
        if options.get("preview") and isinstance(preview, dict):
            import nordic_preview
            nordic_preview.IMAGES = Path(options["preview"])
            samples = max(8, min(256, int(options.get("samples", "48"))))
            image = nordic_preview.render(kit, preview, model, samples)
            print(f"MASON {model}: preview {image.name} ({image.stat().st_size // 1024} KB)")
    print("MASON report " + json.dumps(report))
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    code = main(argv)
    sys.stdout.flush()
    if code:
        sys.exit(code)
