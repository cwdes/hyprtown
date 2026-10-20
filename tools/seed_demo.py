"""Leave one pending Genesis proposal in a running --fake Agora server, so the Approvals panel has
something real to show in a capture (`godot --path . -- --capture=out.png --panel=approvals`).

    AGORA_HOME=<same home as the server> AGORA_PORT=<its port> uv run --project sidecar python tools/seed_demo.py
"""
import asyncio
import json
import os
from pathlib import Path

import websockets


async def main() -> None:
    home = Path(os.environ.get("AGORA_HOME", Path.home() / ".agent-agora"))
    token = (home / "sidecar.token").read_text().strip()
    port = int(os.environ.get("AGORA_PORT", "8765"))
    async with websockets.connect(f"ws://127.0.0.1:{port}") as socket:
        await socket.send(json.dumps({"type": "auth", "token": token}))
        await socket.send(json.dumps({"type": "open", "contractor_id": "genesis"}))
        await socket.send(json.dumps({"type": "say", "contractor_id": "genesis",
                                      "text": "create Coach: plans workouts and keeps the training log", "request_id": "seed-1"}))
        async for raw in socket:
            if json.loads(raw).get("type") == "done":
                break


asyncio.run(main())
