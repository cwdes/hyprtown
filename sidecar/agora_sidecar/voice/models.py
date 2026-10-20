"""Where the local speech models are, and whether they are all there (tools/fetch_voice.py downloads them).

The server never downloads a model: it only looks in the cache folder, by file name and size, each time voice is
used, so models fetched while it runs are found without a restart.
"""
from __future__ import annotations

import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
MANIFEST = ROOT / "data" / "voice_models.json"
STT_MODEL = "whisper-small.en"
TTS_MODEL = "kokoro-v1.0"
FETCH_COMMAND = "python3 tools/fetch_voice.py"


def models_dir() -> Path:
    """AGORA_VOICE_MODELS, else $XDG_CACHE_HOME/agent-agora/voice, else ~/.cache/agent-agora/voice (the same rule as
    tools/fetch_voice.py)."""
    configured = os.environ.get("AGORA_VOICE_MODELS", "")
    if configured:
        return Path(configured).expanduser()
    cache = os.environ.get("XDG_CACHE_HOME", "") or str(Path.home() / ".cache")
    return Path(cache) / "agent-agora" / "voice"


def manifest() -> dict:
    try:
        return json.loads(MANIFEST.read_text(encoding="utf-8"))["models"]
    except (OSError, ValueError, KeyError):
        return {}


def folder(name: str) -> Path:
    return models_dir() / name


def present(name: str) -> bool:
    """Every file of model `name` is in the cache at its listed size."""
    entry = manifest().get(name)
    if not entry:
        return False
    for item in entry["files"]:
        path = folder(name) / item["name"]
        try:
            if path.stat().st_size != item["size"]:
                return False
        except OSError:
            return False
    return True


def missing_text(name: str) -> str:
    return f"The {name} model isn't downloaded. In the project folder: {FETCH_COMMAND}"
