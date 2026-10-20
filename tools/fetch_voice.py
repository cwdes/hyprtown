#!/usr/bin/env python3
"""Download the local speech models listed in data/voice_models.json (DECISIONS 97).

Voice works offline with these: Whisper small.en for speech to text and Kokoro-82M for the agents' voices, about
840 MB together. They go into a cache outside git, never into the repository:

    AGORA_VOICE_MODELS, else $XDG_CACHE_HOME/agent-agora/voice, else ~/.cache/agent-agora/voice

Each file is checked by size and SHA-256 against the manifest; a partial or changed download is refused and removed.
The Agora server only reads them, and never downloads anything itself.

    python3 tools/fetch_voice.py            # fetch anything missing
    python3 tools/fetch_voice.py --verify   # re-check the checksums of what is there
    python3 tools/fetch_voice.py --where    # print the folder and stop
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "data" / "voice_models.json"
HEADERS = {"User-Agent": "Hyprtown-fetch-voice/1.0"}
CHUNK = 1 << 20


def models_dir() -> Path:
    """The same rule as sidecar/agora_sidecar/voice/models.py's models_dir()."""
    configured = os.environ.get("AGORA_VOICE_MODELS", "")
    if configured:
        return Path(configured).expanduser()
    cache = os.environ.get("XDG_CACHE_HOME", "") or str(Path.home() / ".cache")
    return Path(cache) / "agent-agora" / "voice"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(CHUNK), b""):
            digest.update(block)
    return digest.hexdigest()


def fetch(entry: dict, target: Path, verify: bool) -> bool:
    """Downloads `entry` to `target` unless an intact copy is there. Returns True if it downloaded."""
    if target.exists() and target.stat().st_size == entry["size"]:
        if not verify or sha256(target) == entry["sha256"]:
            return False
        print(f"  {target.name}: checksum differs, downloading again")
    target.parent.mkdir(parents=True, exist_ok=True)
    partial = target.with_name(target.name + ".part")
    print(f"  {target.parent.name}/{target.name} ({entry['size'] / 1e6:.0f} MB) from {entry['url']}")
    digest = hashlib.sha256()
    done = 0
    with urllib.request.urlopen(urllib.request.Request(entry["url"], headers=HEADERS), timeout=120) as response, \
            partial.open("wb") as out:
        while True:
            block = response.read(CHUNK)
            if not block:
                break
            out.write(block)
            digest.update(block)
            done += len(block)
            if sys.stdout.isatty():
                print(f"\r    {done / 1e6:.0f} / {entry['size'] / 1e6:.0f} MB", end="", flush=True)
    if sys.stdout.isatty():
        print()
    if done != entry["size"] or digest.hexdigest() != entry["sha256"]:
        partial.unlink(missing_ok=True)
        raise RuntimeError(f"{entry['url']}: expected {entry['size']} bytes with SHA-256 {entry['sha256']}, "
                           f"got {done} bytes with {digest.hexdigest()}; nothing was kept")
    partial.replace(target)
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--verify", action="store_true", help="checksum existing files too")
    parser.add_argument("--where", action="store_true", help="print the models folder and stop")
    args = parser.parse_args()
    folder = models_dir()
    if args.where:
        print(folder)
        return 0
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    print(f"Fetching the voice models into {folder}/ ...")
    downloaded = 0
    for name, model in manifest["models"].items():
        print(f"{name}: {model['what']} Licence: {model['licence']}.")
        for entry in model["files"]:
            downloaded += fetch(entry, folder / name / entry["name"], args.verify)
    total = sum(p.stat().st_size for p in folder.rglob("*") if p.is_file())
    print(f"Done: {downloaded} file(s) downloaded, {total / 1e6:.0f} MB in {folder}.")
    print("A running Hyprtown server finds them the next time you talk (no restart needed); turn Voice on in the "
          "\"?\" sheet.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
