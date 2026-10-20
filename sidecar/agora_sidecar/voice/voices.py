"""Each agent's voice, from the table in data/voices.json (read on every use, so an edit is heard on the next reply)."""
from __future__ import annotations

import json
import zlib
from pathlib import Path

TABLE = Path(__file__).resolve().parents[3] / "data" / "voices.json"
FALLBACK = {"voice": "am_michael", "lang": "en-us", "speed": 1.0, "volume": 1.0, "cloud_voice": "alloy",
            "treatment": {}}


def table() -> dict:
    try:
        return json.loads(TABLE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def profile(contractor_id: str, data: dict | None = None) -> dict:
    """The voice for `contractor_id`: its own entry, or for a contractor created later one of the pool's, chosen by
    its id so it never changes. Always has voice, lang, speed, volume, cloud_voice and treatment."""
    data = table() if data is None else data
    agents = data.get("agents", {})
    if contractor_id in agents:
        return {**FALLBACK, **agents[contractor_id]}
    created = data.get("created", {})
    pool = created.get("pool") or [FALLBACK["voice"]]
    pick = zlib.crc32(contractor_id.encode("utf-8")) % len(pool)
    voice = pool[pick]
    clouds = created.get("cloud_pool") or [FALLBACK["cloud_voice"]]
    return {**FALLBACK, "voice": voice, "lang": created.get("lang", {}).get(voice, "en-us"),
            "cloud_voice": clouds[pick % len(clouds)], "treatment": created.get("treatment", {})}
