"""Measures pop-in in a filmed walk (tools/walk_film.gd): a level of detail swapping, a plant appearing.

    uv run --with numpy --with pillow python tools/film_pops.py /tmp/film --pairs [--route=lodge_post] [--marks=4]

With --pairs (a film made with walk_film.gd --pairs) each step was drawn twice, once as it is and once with the forest's
levels chosen from the step before: the difference between the two is exactly what that step's changes of level and
thinning did to the picture, and nothing else (time stood still between them). For each route it prints how much of
the picture changed that way per metre walked (pixels whose brightness moved by more than STEP of 255), the worst
step, the 95th percentile, and how many steps changed a patch (over SPECK pixels at 1920 by 1080, a small plant up
close or a far tree): a hard switch changes a whole tree or plant in one step, a cross-fade a few pixels in each of
many. What differs between two draws of the very same picture (shadows and global illumination settling after a move;
the film's <route>_<n>_again pictures) is left out.

Without --pairs it looks for pops in an ordinary film: patches of 8 by 8 pixels that change at once, much more than
the patches round them in the frames round them, and stay changed (an edge sliding by changes a little in every
frame, a pop once). The anti-aliasing's history smears a pop over a few frames: film with --taa=off for this.
--marks=N writes the N worst frames with what changed outlined in red (<film>/pops_<route>_<frame>.png)."""
import argparse
import glob
import os
import re

import numpy as np
from PIL import Image

STEP = 12.0
SPECK = 300
BLOCK = 8
RATIO = 2.0
FLOOR = 8.0
WINDOW = 6
REACH = 2


def frames(folder: str, route: str) -> list[str]:
    files = [f for f in glob.glob(os.path.join(folder, f"{route}_*.*")) if re.search(rf"{route}_\d+\.(jpg|png)$", f)]
    return sorted(files, key=lambda f: int(re.findall(r"_(\d+)\.\w+$", f)[0]))


def luma(path: str) -> np.ndarray:
    return np.asarray(Image.open(path).convert("L"), dtype=np.float32)


def blocks(diff: np.ndarray) -> np.ndarray:
    h, w = diff.shape
    h, w = h - h % BLOCK, w - w % BLOCK
    return diff[:h, :w].reshape(h // BLOCK, BLOCK, w // BLOCK, BLOCK).mean(axis=(1, 3))


def spread(grids: np.ndarray, reach: int = REACH) -> np.ndarray:
    """Each patch's largest value within `reach` patches of it (in every picture of `grids`)."""
    result = grids.copy()
    padded = np.pad(grids, ((0, 0), (reach, reach), (reach, reach)))
    h, w = grids.shape[1:]
    for dy in range(-reach, reach + 1):
        for dx in range(-reach, reach + 1):
            result = np.maximum(result, padded[:, reach + dy:reach + dy + h, reach + dx:reach + dx + w])
    return result


def mark(path: str, changed: np.ndarray, out: str) -> None:
    pixels = np.asarray(Image.open(path).convert("RGB")).copy()
    if changed.shape != pixels.shape[:2]:
        changed = np.kron(changed, np.ones((BLOCK, BLOCK), dtype=bool))
        changed = np.pad(changed, ((0, pixels.shape[0] - changed.shape[0]), (0, pixels.shape[1] - changed.shape[1])))
    pixels[changed] = (pixels[changed] * 0.3 + np.array([255, 0, 0]) * 0.7).astype(np.uint8)
    Image.fromarray(pixels).save(out)
    print(f"  -> {out}")


def pairs(folder: str, route: str, marks: int, speed: float, fps: float) -> None:
    files = frames(folder, route)
    if not files:
        print(f"{route}: no frames")
        return
    changed = []
    for path in files:
        now = luma(path)
        last = luma(re.sub(r"_(\d+)\.(\w+)$", r"_\1_last.\2", path))
        again = re.sub(r"_(\d+)\.(\w+)$", r"_\1_again.\2", path)
        unsteady = np.abs(now - luma(again)) > STEP if os.path.exists(again) else np.zeros(now.shape, dtype=bool)
        changed.append((np.abs(now - last) > STEP) & ~unsteady)
    scale = 1920 * 1080 / changed[0].size
    counts = np.array([c.sum() for c in changed]) * scale
    metres = len(files) * speed / fps
    print(f"{route}: {len(files)} steps, {metres:.0f} m: {counts.sum() / max(metres, 1):.0f} pixels changed by levels a metre "
          f"(at 1920x1080), worst step {counts.max():.0f}, 95th percentile {np.percentile(counts, 95):.0f}, "
          f"{(counts > SPECK).sum()} steps over {SPECK} pixels")
    for i in sorted(np.argsort(-counts)[:marks]):
        if counts[i] > 0:
            print(f"  step {i} ({i * speed / fps:.1f} m): {counts[i]:.0f} pixels")
            mark(files[i], changed[i], os.path.join(folder, f"pops_{route}_{i:04d}.png"))


def pops(folder: str, route: str, marks: int, speed: float, fps: float) -> None:
    files = frames(folder, route)
    if len(files) < 2 * WINDOW + 3:
        print(f"{route}: too few frames ({len(files)})")
        return
    pictures = [luma(path) for path in files]
    # changes[i]: from picture i to i + 1; across[i]: from picture i to i + 2 (over picture i + 1).
    changes = np.stack([blocks(np.abs(b - a)) for a, b in zip(pictures, pictures[1:])])
    across = np.stack([blocks(np.abs(b - a)) for a, b in zip(pictures, pictures[2:])])
    nearby = spread(changes)
    popped = np.zeros(changes.shape, dtype=bool)
    for i in range(len(changes) - 1):
        before = nearby[max(0, i - WINDOW):max(0, i - 1)]
        after = nearby[i + 2:i + WINDOW + 1]
        if len(before) < 2 or len(after) < 2:
            continue
        around = np.maximum(before.max(axis=0), after.max(axis=0))
        popped[i] = (changes[i] > around * RATIO + FLOOR) & (across[i] > changes[i] * 0.6)
    counts = popped.reshape(len(popped), -1).sum(axis=1)
    metres = len(files) * speed / fps
    print(f"{route}: {len(files)} frames, {metres:.0f} m, {counts.sum()} pops ({counts.sum() / max(metres, 1):.1f} a metre), "
          f"worst {counts.max()} in a frame")
    for i in sorted(np.argsort(-counts)[:marks]):
        if counts[i] > 0:
            print(f"  frame {i + 1} ({(i + 1) * speed / fps:.1f} m): {counts[i]} pops")
            mark(files[i + 1], popped[i], os.path.join(folder, f"pops_{route}_{i + 1:04d}.png"))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("folder")
    parser.add_argument("--route", default="")
    parser.add_argument("--pairs", action="store_true")
    parser.add_argument("--marks", type=int, default=0)
    parser.add_argument("--speed", type=float, default=5.0)
    parser.add_argument("--fps", type=float, default=60.0)
    args = parser.parse_args()
    routes = [args.route] if args.route else sorted({re.sub(r"_\d+(_last|_again)?$", "", os.path.splitext(os.path.basename(f))[0])
                                                     for f in glob.glob(os.path.join(args.folder, "*_[0-9]*.*"))
                                                     if not os.path.basename(f).startswith("pops_")})
    for route in routes:
        (pairs if args.pairs else pops)(args.folder, route, args.marks, args.speed, args.fps)


if __name__ == "__main__":
    main()
