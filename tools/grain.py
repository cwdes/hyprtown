"""Grain in frames filmed with the camera held still (tools/grain.gd), for each tag and view:

- `mean`: the mean absolute difference between consecutive frames, per channel, in thousandths of full scale
  (DECISIONS 80's measure). It counts everything that changes: grain, but also the wind in the needles, the waterfall and
  the water, which move with no grain at all.
- `still`: the same over only the pixels where nothing moves (with --still=<tag>: the pixels that never change in that
  tag's films; a renderer without temporal anti-aliasing, such as High, draws a still surface exactly the same every
  frame). This is grain alone: the shimmer of surfaces that should be still.
- `flicker`: the share of pixels that change by more than FLICKER of 255 from one frame to the next (moving things
  included).

    uv run --with numpy --with pillow python tools/grain.py /tmp/grain --tags=high,ultra [--still=high]

Name tags without a view's name in them; --tags is needed when a tag has an underscore in it.

Static grain (DECISIONS 113): a frozen dither doesn't change from frame to frame, so the measures above can't see it.
With --spatial=<reference tag> the folder holds single stills, <tag>_<view>.png (tools/shot.gd --still --files=name
--out=<folder>/<tag>), and the reference is the same frames converged and noise-free: shot.gd's
--set=upscaler="spatial",taa=true,render_scale=2.0 (TAA at a 3D scale of 2, held still for 60 frames, so every per-pixel
filter has turned through its rotations and each pixel is box-filtered from four). For each tag and view it reports:

- `grain`: the RMS, in levels of 255, of the difference between the picture's fine detail and the reference's (each
  minus its own 3x3 box blur, in luma): detail both have cancels, and what is left is noise and aliasing;
- `detail`: the picture's mean absolute Laplacian as a share of the reference's (DECISIONS 84's measure of sharpness),
  so a fix that blurs the noise away shows here as lost detail.

    uv run --with numpy --with pillow python tools/grain.py /tmp/stills --spatial=ref --tags=main,ultra"""
import argparse
import glob
import os
import re
from collections import defaultdict

import numpy as np
from PIL import Image

FLICKER = 8


def films(folder: str) -> dict:
    found = defaultdict(list)
    for path in glob.glob(os.path.join(folder, "*.png")):
        match = re.match(r"(.+)_(\d+)\.png$", os.path.basename(path))
        if match:
            found[match.group(1)].append((int(match.group(2)), path))
    return {key: [p for _, p in sorted(frames)] for key, frames in found.items()}


def changes(frames: list):
    """Each consecutive pair's absolute difference, one at a time."""
    last = None
    for path in frames:
        image = np.asarray(Image.open(path).convert("RGB"), dtype=np.int16)
        if last is not None:
            yield np.abs(image - last)
        last = image


def luma(path: str) -> np.ndarray:
    image = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)
    return image @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)


def high_pass(image: np.ndarray) -> np.ndarray:
    padded = np.pad(image, 1, mode="edge")
    rows, columns = image.shape
    box = sum(padded[dy:dy + rows, dx:dx + columns] for dy in range(3) for dx in range(3)) / 9.0
    return image - box


def laplacian(image: np.ndarray) -> float:
    return float(np.abs(4 * image[1:-1, 1:-1] - image[:-2, 1:-1] - image[2:, 1:-1] - image[1:-1, :-2]
        - image[1:-1, 2:]).mean())


def spatial(folder: str, reference: str, tags: list) -> None:
    """Static grain: each still's fine detail against the converged reference's (see the module's doc)."""
    found = glob.glob(os.path.join(folder, reference + "_*.png"))
    views = sorted(os.path.basename(p)[len(reference) + 1:-4] for p in found)
    print(f"{'view':34s}" + "".join(f"{t[:20]:>22s}" for t in tags))
    print(f"{'':34s}" + "".join(f"{'grain  detail':>22s}" for _ in tags))
    totals = defaultdict(list)
    for view in views:
        ref = luma(os.path.join(folder, f"{reference}_{view}.png"))
        ref_fine = high_pass(ref)
        ref_detail = laplacian(ref)
        line = f"{view:34s}"
        for t in tags:
            path = os.path.join(folder, f"{t}_{view}.png")
            if not os.path.exists(path):
                line += f"{'-':>22s}"
                continue
            image = luma(path)
            grain = float(np.sqrt(((high_pass(image) - ref_fine) ** 2).mean()))
            detail = laplacian(image) / ref_detail * 100.0
            totals[t].append((grain, detail))
            line += f"{grain:14.2f} {detail:6.0f}%"
        print(line)
    line = f"{'mean':34s}"
    for t in tags:
        rows = np.array(totals[t]) if totals[t] else None
        line += f"{rows[:, 0].mean():14.2f} {rows[:, 1].mean():6.0f}%" if rows is not None else f"{'-':>22s}"
    print(line)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("folder")
    parser.add_argument("--tags", default="")
    parser.add_argument("--still", default="", help="the tag whose unchanging pixels are the still surfaces")
    parser.add_argument("--spatial", default="", help="the converged reference's tag: measure static grain in stills")
    args = parser.parse_args()
    if args.spatial:
        spatial(args.folder, args.spatial, [t for t in args.tags.split(",") if t])
        return
    found = films(args.folder)
    wanted = [t for t in args.tags.split(",") if t]
    if args.still and args.still not in wanted:
        wanted.append(args.still)
    by_tag = defaultdict(dict)
    views = []
    for key in sorted(found):
        # The longest tag that names this film (ng_mb5_Hall is ng_mb5's, not ng's).
        tag = max((t for t in wanted if key.startswith(t + "_")), key=len, default=None) if wanted else key.split("_", 1)[0]
        if tag is None or len(found[key]) < 2:
            continue
        view = key[len(tag) + 1:]
        if view not in views:
            views.append(view)
        by_tag[tag][view] = found[key]
    masks = {}
    if args.still:
        for view, frames in by_tag[args.still].items():
            mask = None
            for delta in changes(frames):
                still = delta.max(-1) == 0
                mask = still if mask is None else mask & still
            masks[view] = mask
    tags = wanted or sorted(by_tag)
    width = 30 if masks else 22
    print(f"{'view':24s}" + "".join(f"{t[:width - 2]:>{width}s}" for t in tags))
    label = "mean  still  flicker%" if masks else "mean  flicker%"
    print(f"{'':24s}" + "".join(f"{label:>{width}s}" for _ in tags))
    totals = defaultdict(list)
    for view in views:
        line = f"{view:24s}"
        for t in tags:
            frames = by_tag[t].get(view)
            if not frames:
                line += f"{'-':>{width}s}"
                continue
            means, flickers, stills = [], [], []
            for delta in changes(frames):
                means.append(delta.mean())
                flickers.append((delta.max(-1) > FLICKER).mean())
                if view in masks:
                    stills.append(delta[masks[view]].mean())
            mean = np.mean(means) / 255.0 * 1000.0
            flicker = np.mean(flickers) * 100.0
            if view in masks:
                still = np.mean(stills) / 255.0 * 1000.0
                line += f"{mean:10.2f} {still:6.2f} {flicker:8.2f}%"
                totals[t].append([mean, still, flicker])
            else:
                line += f"{mean:10.2f} {flicker:8.2f}%" + " " * (width - 20)
                totals[t].append([mean, flicker])
        print(line)
    line = f"{'mean':24s}"
    for t in tags:
        rows = np.array(totals[t]) if totals[t] else None
        if rows is None:
            line += f"{'-':>{width}s}"
        elif rows.shape[1] == 3:
            line += f"{rows[:, 0].mean():10.2f} {rows[:, 1].mean():6.2f} {rows[:, 2].mean():8.2f}%"
        else:
            line += f"{rows[:, 0].mean():10.2f} {rows[:, 1].mean():8.2f}%" + " " * (width - 20)
    print(line)
    if masks:
        print("still surfaces: " + ", ".join(f"{v} {m.mean() * 100:.0f}% of the picture" for v, m in masks.items()))


if __name__ == "__main__":
    main()
