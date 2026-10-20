"""How far each variant's picture is from the first one's (tools/budget_probe.gd --shots=<folder>; DECISIONS 101, 124).

The folder holds <view>__<variant index>.png; for every view and variant after 0 it prints the mean absolute difference
over all channels in levels of 255, the 99.9th percentile, the largest, and the share of pixels whose largest channel
difference is over 8 levels. Frames saved in a row (--shot-frames) are averaged first. Include `base` twice in the probe's variants to see the noise floor (two identical draws).
With --amplify=<folder> it also writes each difference image x8 there, for looking at where the change is.

    uv run --with numpy --with pillow python tools/pixel_diff.py <folder> [--variants="a;b;c"] [--amplify=<folder>]
"""
import argparse
import glob
import os
import re
from collections import defaultdict

import numpy as np
from PIL import Image


def load(path: str) -> np.ndarray:
    """The picture, averaged with the frames saved after it (<view>__<index>_<k>.png), as floats."""
    stem = path[:-4]
    frames = [path] + sorted(glob.glob(stem + "_*.png"))
    return np.mean([np.asarray(Image.open(f).convert("RGB"), dtype=np.float32) for f in frames], axis=0)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("folder")
    parser.add_argument("--variants", default="", help="the probe's --variants (names for the indices, separated by ;)")
    parser.add_argument("--amplify", default="")
    args = parser.parse_args()
    names = args.variants.split(";") if args.variants else []
    views = defaultdict(dict)
    for path in glob.glob(os.path.join(args.folder, "*__*.png")):
        match = re.match(r"(.+)__(\d+)\.png$", os.path.basename(path))  # the first of each run of frames
        if match:
            views[match.group(1)][int(match.group(2))] = path
    totals = defaultdict(list)
    for view in sorted(views):
        shots = views[view]
        if 0 not in shots:
            continue
        base = load(shots[0])
        for index in sorted(shots):
            if index == 0:
                continue
            diff = np.abs(load(shots[index]) - base)
            mean = float(diff.mean())
            p999 = float(np.percentile(diff, 99.9))
            over = float((diff.max(axis=2) > 8).mean() * 100.0)
            name = names[index] if index < len(names) else str(index)
            totals[name].append((mean, p999, over, int(diff.max())))
            print(f"{view:28s} {name:40s} mean {mean:6.3f}  p99.9 {p999:5.1f}  max {int(diff.max()):3d}  >8: {over:6.3f}%")
            if args.amplify:
                os.makedirs(args.amplify, exist_ok=True)
                Image.fromarray(np.clip(diff * 8, 0, 255).astype(np.uint8)).save(
                    os.path.join(args.amplify, f"{view}__{index}_x8.png"))
    for name, rows in totals.items():
        values = np.array(rows, dtype=float)
        print(f"ALL {name:40s} mean {values[:, 0].mean():6.3f} (worst {values[:, 0].max():.3f})  "
              f"p99.9 worst {values[:, 1].max():5.1f}  >8 worst {values[:, 2].max():.3f}%  max {int(values[:, 3].max())}"
              f"  over {len(rows)} views")


if __name__ == "__main__":
    main()
