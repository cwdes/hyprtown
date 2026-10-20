#!/usr/bin/env python3
"""Measure the Nordic world's ambient sounds (assets/external/freesound/, fetched by tools/fetch_assets.py) so
scripts/nordic/ambience.gd can play each at the loudness it should have, whatever level it was recorded at.

    python3 tools/sound_levels.py                 # every file's loudness, and each one-shot recording's calls
    python3 tools/sound_levels.py --wav DIR       # the loudness of recordings of the mix (tools/ambience_levels.gd)

For each file: its integrated loudness (EBU R128, LUFS) and true peak. For the one-shot recordings (gulls, waders, the
raven, the mooring line) it also finds the calls in them: stretches louder than the recording's quiet floor by
CALL_OVER dB (ffmpeg's silencedetect), padded a little, between MIN_CALL and MAX_CALL seconds, each with its own
loudness. It prints them as ambience.gd's SOUNDS table takes them. For the footstep recordings (manifest "steps": true) it finds the
single steps instead (steps(): where the 10 ms level jumps STEP_RISE dB within 30 ms, a step at least STEP_GAP s after
the last), each cut from just before its strike to just before the next (at most STEP_LONGEST s) with its own level: the
loudest 100 ms's RMS (dBFS), since a step is too short for a gated loudness; scripts/nordic/footsteps.gd plays each so
that level lands where it should. Needs ffmpeg; no Python packages.
"""
from __future__ import annotations

import argparse
import array
import math
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FOLDER = ROOT / "assets" / "external" / "freesound"
MANIFEST = ROOT / "assets" / "manifest.json"
CALL_OVER = 14.0
# Calls quieter than a recording's loudest by more than this are left out (a distant bird under the near one).
CALL_RANGE = 12.0
MIN_CALL = 0.5
MAX_CALL = 4.5
PAD = 0.12


def loudness(path: Path, start: float | None = None, length: float | None = None) -> tuple[float, float]:
    """Integrated loudness (LUFS) and true peak (dBTP) of `path`, or of a stretch of it."""
    cut = []
    if start is not None:
        cut = ["-ss", f"{start:.3f}", "-t", f"{length:.3f}"]
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", *cut, "-i", str(path), "-af", "ebur128=peak=true",
                          "-f", "null", "-"], capture_output=True, text=True).stderr
    tail = err[err.rfind("Summary"):]
    lufs = re.search(r"I:\s+(-?[\d.]+|-inf) LUFS", tail)
    peak = re.search(r"Peak:\s+(-?[\d.]+|-inf) dBFS", tail)
    return (float(lufs.group(1)) if lufs and lufs.group(1) != "-inf" else -70.0,
            float(peak.group(1)) if peak and peak.group(1) != "-inf" else -70.0)


def duration(path: Path) -> float:
    out = subprocess.run(["ffprobe", "-v", "quiet", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True).stdout
    return float(out.strip() or 0)


def floor_db(path: Path) -> float:
    """The recording's quiet floor: the 20th percentile of its 100 ms RMS levels (dBFS)."""
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af",
                          "aresample=16000,asetnsamples=1600,astats=metadata=1:reset=1,"
                          "ametadata=print:key=lavfi.astats.Overall.RMS_level", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    levels = sorted(float(v) for v in re.findall(r"RMS_level=(-?[\d.]+)", err))
    return levels[len(levels) // 5] if levels else -60.0


def calls(path: Path) -> list[list[float]]:
    """The calls in a one-shot recording: [start, length, loudness] each."""
    threshold = floor_db(path) + CALL_OVER
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af",
                          f"silencedetect=noise={threshold:.1f}dB:d=0.3", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    total = duration(path)
    quiet = [(float(a), float(b)) for a, b in re.findall(r"silence_start: (-?[\d.]+)[\s\S]*?silence_end: ([\d.]+)", err)]
    loud = []
    at = 0.0
    for begin, end in quiet:
        if begin > at:
            loud.append((at, begin))
        at = end
    if at < total:
        loud.append((at, total))
    result = []
    for begin, end in loud:
        begin = max(begin - PAD, 0.0)
        end = min(end + PAD, total)
        if end - begin < MIN_CALL:
            continue
        end = min(end, begin + MAX_CALL)
        level, _ = loudness(path, begin, end - begin)
        if level > -60.0:
            result.append([round(begin, 2), round(end - begin, 2), round(level, 1)])
    loudest = max((cut[2] for cut in result), default=-70.0)
    return [cut for cut in result if cut[2] >= loudest - CALL_RANGE]


STEP_RISE = 12.0
STEP_GAP = 0.28
STEP_LONGEST = 0.5
STEP_RANGE = 9.0
STEP_RATE = 16000


def envelope(path: Path, window: float = 0.01) -> list[float]:
    """The recording's level (dBFS) in `window`-second steps, mono."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(STEP_RATE), "-f", "s16le", "-"],
                         capture_output=True).stdout
    samples = array.array("h", raw)
    size = int(STEP_RATE * window)
    levels = []
    for start in range(0, len(samples) - size, size):
        chunk = samples[start:start + size]
        power = sum(v * v for v in chunk) / size
        levels.append(10.0 * math.log10(power / (32768.0 ** 2)) if power > 0 else -100.0)
    return levels


def steps(path: Path, start: float = 0.0, end: float = 1e9) -> list[list[float]]:
    """The single steps in a footstep recording between `start` and `end` s: [start, length, level dBFS] each."""
    levels = envelope(path)
    floor = sorted(levels)[len(levels) // 5] if levels else -60.0
    onsets = []
    for k in range(3, len(levels)):
        t = k * 0.01
        if t < start or t > end:
            continue
        if levels[k] - min(levels[k - 3:k]) > STEP_RISE and levels[k] > floor + STEP_RISE \
                and (not onsets or t - onsets[-1] > STEP_GAP):
            onsets.append(t)
    cuts = []
    for index, onset in enumerate(onsets):
        begin = max(onset - 0.03, 0.0)
        stop = min(onsets[index + 1] - 0.03 if index + 1 < len(onsets) else onset + STEP_LONGEST, begin + STEP_LONGEST)
        first, last = int(begin * 100), int(stop * 100)
        window = levels[first:last]
        if len(window) < 10:
            continue
        # The loudest 100 ms (ten 10 ms levels, as power).
        best = max(10.0 * math.log10(sum(10 ** (v / 10.0) for v in window[i:i + 10]) / 10.0) for i in range(len(window) - 9))
        cuts.append([round(begin, 3), round(stop - begin, 3), round(best, 1)])
    loudest = sorted(cut[2] for cut in cuts)[int(len(cuts) * 0.9)] if cuts else -70.0
    return [cut for cut in cuts if loudest - STEP_RANGE <= cut[2] <= loudest + 1.5]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--wav", help="measure recordings of the mix in this folder instead")
    parser.add_argument("--gd", action="store_true", help="print ambience.gd's SOUNDS entries (one-shots merged by kind)")
    args = parser.parse_args()
    if args.wav:
        for path in sorted(Path(args.wav).glob("*.wav")):
            level, peak = loudness(path)
            print(f"{path.stem:28} {level:6.1f} LUFS  peak {peak:6.1f} dBTP")
        return 0
    manifest = json.loads(MANIFEST.read_text())["freesound"]
    kinds: dict[str, list] = {}
    for name, entry in manifest["sounds"].items():
        path = FOLDER / entry["file"]
        if not path.exists():
            print(f"{name}: missing {path} (python3 tools/fetch_assets.py)")
            continue
        level, peak = loudness(path)
        line = {"file": entry["file"], "lufs": round(level, 1), "peak": round(peak, 1), "seconds": round(duration(path), 1)}
        if entry.get("steps"):
            span = entry.get("walk", [0.0, 1e9])
            line["cuts"] = steps(path, span[0], span[1])
            kinds.setdefault(name, []).extend([[entry["file"], *cut] for cut in line["cuts"]])
        elif entry.get("calls"):
            line["cuts"] = calls(path)
            kind = name.rsplit("_", 1)[0] if name[-1].isdigit() else name
            kinds.setdefault(kind, []).extend([[entry["file"], *cut] for cut in line["cuts"]])
        if not args.gd:
            print(name, json.dumps(line))
        elif not entry.get("calls"):
            print(f'\t"{name}": {{"file": "{entry["file"]}", "lufs": {line["lufs"]}}},')
    if args.gd:
        for kind, cuts in kinds.items():
            print(f'\t"{kind}": {{"cuts": [')
            for cut in cuts:
                print(f'\t\t["{cut[0]}", {cut[1]}, {cut[2]}, {cut[3]}],')
            print("\t]},")
    return 0


if __name__ == "__main__":
    sys.exit(main())
