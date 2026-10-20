#!/usr/bin/env python3
"""Renders every agent's voice saying the same two lines into docs/voice/samples/ (DECISIONS 97), to listen and pick.

For each agent in data/voices.json: `<agent>.wav` (its voice as the game speaks it: the base voice and its
treatment), `<agent>-untreated.wav` (the base voice alone) and `<agent>-alt-<voice>.wav` (each alternate base voice
with the same treatment). Each file is mono 16-bit WAV under 300 KB. Each is also heard back through Whisper, so a
treatment that costs intelligibility shows up in the printed table (the words it missed).

    uv run --project sidecar python tools/voice_samples.py            # needs python3 tools/fetch_voice.py first
    uv run --project sidecar python tools/voice_samples.py genesis    # just these agents
"""
from __future__ import annotations

import re
import sys
import time
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "sidecar"))

import numpy as np  # noqa: E402

from agora_sidecar.voice import dsp, engines, models, voices  # noqa: E402

OUT = ROOT / "docs" / "voice" / "samples"
LIMIT = 300_000
GAP = 0.45


def write(path: Path, samples: np.ndarray, rate: int) -> int:
    """Mono 16-bit WAV, at the voice's rate if it fits under LIMIT, else at the highest rate that does."""
    for target in (rate, 22050, 16000):
        data = engines.resample(samples, rate, target) if target != rate else samples
        pcm = (np.clip(data, -1, 1) * 32767).astype("<i2").tobytes()
        if len(pcm) + 44 <= LIMIT or target == 16000:
            with wave.open(str(path), "wb") as out:
                out.setnchannels(1)
                out.setsampwidth(2)
                out.setframerate(target)
                out.writeframes(pcm)
            return target
    return rate


def say(tts, lines: list[str], profile: dict, treated: bool) -> tuple[np.ndarray, int]:
    parts = []
    rate = 24000
    for line in lines:
        samples, rate = tts.synthesize(line, profile)
        if treated:
            samples = dsp.treat(samples, rate, profile.get("treatment"))
        else:
            samples = dsp.normalise(np.asarray(samples, dtype=np.float64)).astype(np.float32)
        parts += [samples, np.zeros(int(rate * GAP), dtype=np.float32)]
    return np.concatenate(parts[:-1]), rate


def missed(stt, samples: np.ndarray, rate: int, lines: list[str]) -> str:
    heard = stt.transcribe(engines.resample(samples, rate, engines.STT_RATE), "Genesis, Builder, Mailman.")
    want = re.findall(r"[a-z']+", " ".join(lines).lower())
    got = set(re.findall(r"[a-z']+", heard.lower().replace("harbor", "harbour")))
    lost = [w for w in want if w not in got]
    return ", ".join(lost) if lost else "-"


def main() -> int:
    tts, stt = engines.LocalKokoro(), engines.LocalWhisper()
    for part in (tts, stt):
        if not part.status()["ready"]:
            print(part.status()["detail"])
            return 1
    table = voices.table()
    lines = table["samples"]["lines"]
    wanted = sys.argv[1:] or list(table["agents"])
    OUT.mkdir(parents=True, exist_ok=True)
    print(f"{'file':38} {'rate':>6} {'KB':>5} {'render':>7}  missed by Whisper")
    for agent in wanted:
        profile = voices.profile(agent, table)
        takes = [(f"{agent}.wav", profile, True), (f"{agent}-untreated.wav", profile, False)]
        takes += [(f"{agent}-alt-{alt}.wav", {**profile, "voice": alt, "lang": "en-gb" if alt.startswith("b") else "en-us"},
                   True) for alt in profile.get("alternates", [])]
        for name, chosen, treated in takes:
            started = time.monotonic()
            samples, rate = say(tts, lines, chosen, treated)
            took = time.monotonic() - started
            written = write(OUT / name, samples, rate)
            size = (OUT / name).stat().st_size
            print(f"{name:38} {written:>6} {size // 1000:>5} {took:>6.2f}s  {missed(stt, samples, rate, lines)}")
    print(f"Models from {models.models_dir()}; samples in {OUT.relative_to(ROOT)}/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
