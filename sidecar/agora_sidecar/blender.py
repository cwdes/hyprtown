"""The Mason's Blender builds, always in the sandbox (DECISIONS 187).

The aim is wide Blender access for low-friction building, made safe by the sandbox. The Mason writes Blender scripts for its buildings (tools/blender/mason/<name>.py, workspace.py's
BLENDER_SCRIPTS); this runs them, one Blender process each, as tools/blender/mason_build.py (the owner's runner) in the
sandbox that runs everything else a task wrote (sandbox.run, sandbox_linux.command): no network, no home folder (an
empty one of the run's), no other programs, /tmp and the rest of the disk not there, writes only to the task's private
copy and the run's output folder; Blender's own folder and the fetched textures read-only; the GPU's render nodes only
for a preview render. What it makes is assets/nordic/mason/<model>.glb in the copy (workspace.MASON_ART), checked as
data like any other file of the change before the commit and the merge (workspace.glb_problems).

The security line: Blender Python is arbitrary code, so a script the Mason wrote runs ONLY here. Nothing else runs one:
tools/blender/build.sh builds only the owner's own models (build_nordic.py's MODULES); the runner refuses to start
without the flag this sets inside the sandbox; tools/blender/mason.sh (for the owner) runs one through main() below, in
the same sandbox, on a throwaway copy, and copies back only the checked .glb files. AGENTS.md says so.

    python -m agora_sidecar.blender <name> [--preview]     # what tools/blender/mason.sh runs
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import shutil
import sys
from pathlib import Path

from . import sandbox
from . import workspace as ws_module

BUILD_TIMEOUT = 240.0
PREVIEW_TIMEOUT = 900.0
RUNNER = "tools/blender/mason_build.py"
_MODEL = re.compile(r"^MASON ([a-z][a-z0-9_]*): (\d+) triangles, bounds (\[[^\]]*\]) \.\. (\[[^\]]*\])", re.M)
_ERROR = re.compile(r"^MASON ERROR (.*)$", re.M)
_REPORT = re.compile(r"^MASON report (\{.*\})$", re.M)


def script_names(paths: list[str], root: Path | None = None) -> list[str]:
    """The Mason's scripts among a change's paths (tools/blender/mason/<name>.py), by name; with `root`, only those
    still there (a deleted script builds nothing)."""
    names = []
    for path in paths:
        if ws_module.blender_script(path) and (root is None or (root / path).is_file()):
            name = path[len(ws_module.BLENDER_SCRIPTS):-3]
            if name not in names:
                names.append(name)
    return names


def models_in(paths: list[str]) -> list[str]:
    """The Mason's models among a change's paths (assets/nordic/mason/<model>.glb), by name."""
    return [path[len(ws_module.MASON_ART):-4] for path in paths if ws_module.mason_art(path)]


def touches_buildings(paths: list[str]) -> bool:
    """Whether a change touches the Mason's buildings: a script of its own or a model."""
    return any(ws_module.blender_script(path) or ws_module.mason_art(path) for path in paths)


def argv(name: str, preview: Path | None = None, samples: int = 48) -> list[str]:
    return [str(sandbox.BLENDER), "--background", "--factory-startup", "--python-exit-code", "1", "--python", RUNNER,
            "--", name, *([f"--preview={preview}", f"--samples={samples}"] if preview else [])]


async def build(root: Path, repo: Path, out: Path, names: list[str], preview: bool = False) -> dict:
    """Build each script's models in the sandbox, in the copy at `root`. Returns {"ran", "passed", "summary", "excerpt",
    "models": {model: {"triangles", "min", "max"}}, "previews": [jpg paths in out], "seconds", "log"}. The caller holds
    the machine's GPU turn (concurrency.godot_turn): this takes no lock of its own."""
    result = {"ran": False, "passed": False, "summary": "", "excerpt": "", "models": {}, "previews": [], "seconds": 0.0,
              "log": ""}
    problem = sandbox.blender_problem()
    if problem:
        result["summary"] = f"the Blender build didn't run: {problem}"
        return result
    result["ran"] = True
    said, failed = [], []
    for name in names:
        folder = out / "previews" / name if preview else None
        if folder:
            folder.mkdir(parents=True, exist_ok=True)
        run = await sandbox.run(argv(name, folder), cwd=root, out=out, name=f"blender-{name}", writable=[root],
                                readable=[sandbox.BLENDER.parent, repo / "assets" / "external"],
                                timeout=PREVIEW_TIMEOUT if preview else BUILD_TIMEOUT,
                                extra_env={"AGORA_BLENDER_SANDBOX": "1", "PYTHONDONTWRITEBYTECODE": "1"},
                                render=preview)
        result["seconds"] += run.seconds
        result["log"] = str(out / f"blender-{name}.log")
        errors = _ERROR.findall(run.output)
        report = _REPORT.search(run.output)
        if run.timed_out:
            failed.append(f"{name}: timed out after {int(run.seconds)} s")
        elif run.code != 0 or errors or not report:
            failed.append(f"{name}: " + (errors[0] if errors else f"Blender exited with code {run.code}"))
            result["excerpt"] += _tail(run.output) + "\n"
        else:
            models = json.loads(report.group(1))
            result["models"].update(models)
            said += [f"{model} ({info['triangles']:,} triangles, bounds {info['min']} .. {info['max']})"
                     for model, info in models.items()]
        if folder:
            result["previews"] += [path for path in sorted(folder.glob("*.jpg")) if _plain(path, folder)]
    result["passed"] = not failed
    result["summary"] = ("built " + "; ".join(said)) if not failed else "; ".join(failed)
    result["excerpt"] = result["excerpt"].strip()[:6000]
    return result


def _tail(output: str, lines: int = 30) -> str:
    """The end of Blender's output, where a script's traceback is, without its startup chatter."""
    kept = [line for line in output.splitlines() if line.strip() and not line.startswith(("Blender ", "Read prefs",
                                                                                           "00:0"))]
    return "\n".join(kept[-lines:])


def _plain(path: Path, folder: Path) -> bool:
    """A plain JPEG file directly in folder (the pictures come back from a sandboxed run)."""
    try:
        info = os.lstat(path)
    except OSError:
        return False
    if not os.path.isfile(path) or os.path.islink(path) or info.st_nlink != 1 or info.st_size > 4_000_000:
        return False
    if Path(os.path.realpath(path)).parent != Path(os.path.realpath(folder)):
        return False
    with open(path, "rb") as handle:
        return handle.read(3) == b"\xff\xd8\xff"


# ---- for the owner: tools/blender/mason.sh ---------------------------------------------------------------------------

def main(args: list[str]) -> int:
    """Build one of the Mason's scripts from the owner's checkout as it is committed, in the sandbox, on a throwaway
    copy, and copy only the checked models back into the checkout's assets/nordic/mason/."""
    from .store import agora_home
    names = [arg for arg in args if not arg.startswith("--")]
    if len(names) != 1:
        print("usage: tools/blender/mason.sh <name> [--preview]   (tools/blender/mason/<name>.py)")
        return 2
    repo = ws_module.repo_root()
    if not (repo / ws_module.BLENDER_SCRIPTS / f"{names[0]}.py").is_file():
        print(f"There is no {ws_module.BLENDER_SCRIPTS}{names[0]}.py in {repo}.")
        return 2
    problem = sandbox.blender_problem()
    if problem:
        print(f"Not built: {problem}. A Mason script never runs outside the sandbox.")
        return 1
    tree = agora_home() / "worktrees" / f"blender-{names[0]}"
    out = agora_home() / "sandbox" / "blender" / names[0]
    shutil.rmtree(out, ignore_errors=True)
    # The committed files only (no fetched textures or import cache: a build needs neither; a preview without the
    # textures is drawn in the materials' plain colours).
    ws_module.remove_detached(repo, tree)
    tree.parent.mkdir(parents=True, exist_ok=True)
    ws_module.git(repo, "worktree", "add", "--detach", "--quiet", str(tree), "HEAD")
    try:
        built = asyncio.run(build(tree, repo, out, names, preview="--preview" in args))
        print(built["summary"])
        if built["excerpt"]:
            print(built["excerpt"])
        if not built["passed"]:
            return 1
        for model in built["models"]:
            source = tree / ws_module.MASON_ART / f"{model}.glb"
            if source.is_symlink() or not source.is_file():
                print(f"{model}: no model was written")
                return 1
            data = source.read_bytes()
            problems = ws_module.glb_problems(data)
            if problems:
                print(f"{model}: not copied: {'; '.join(problems)}")
                return 1
            target = repo / ws_module.MASON_ART / f"{model}.glb"
            target.parent.mkdir(parents=True, exist_ok=True)
            temp = target.with_name(target.name + ".agora-tmp")
            temp.write_bytes(data)
            os.replace(temp, target)
            print(f"Wrote {target}")
        for path in built["previews"]:
            print(f"Preview: {path}")
        return 0
    finally:
        ws_module.remove_detached(repo, tree)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
