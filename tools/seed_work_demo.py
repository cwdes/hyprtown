"""Starts real work on a running --fake Agora server, so the agents can be filmed at it (tools/review_motion.sh
--server, docs/images/nordic/working/): every piece of it is the offline test server's own made-up work, labelled
SAMPLE, started the way the owner's buttons start it.

    AGORA_HOME=<the server's home> AGORA_PORT=<its port> uv run --project sidecar python tools/seed_work_demo.py \
        --work=run|round|chat|errand|lab|lab_fail [--after=SECONDS]

  run        Builder's scripted, labelled sample run: Builder at its console, its helpers at their benches
  round      one of Genesis' rounds now: Genesis at its map table
  lab        the Lab lead's scripted sample run (runs.py, DECISIONS 167): its phases in the lab, reading, at the screen
             of the file it reads, a script on the data, the checks, the commit, done; lab_fail ends it failed
  chat       the owner asks Genesis "research rainfall records for me" in its chat: the offline model's turn
             searches and reads a page (activity.py's record), and Genesis, at home, goes to its map table while the
             turn's tools run; this waits for the turn to end
  errand     a made-up records delivery (SAMPLE rows) saved to the Lab's drop, and the Mailman's errand: he walks it to
             the Lab with the envelope, they say the record's lines, the Analyst takes it (errands.py, DECISIONS 166)
The server should be started with AGORA_SAMPLE_PACE (seconds a made-up step takes) so the work lasts long enough to
see. It refuses the live server's port (8765).
"""
import argparse
import asyncio
import json
import os
import sys
from pathlib import Path

import websockets

MESSAGES = {
    "run": {"type": "start_sample_run", "contractor_id": "builder"},
    "lab": {"type": "start_sample_run", "contractor_id": "lab"},
    "lab_fail": {"type": "start_sample_run", "contractor_id": "lab", "fail": True},
    "round": {"type": "genesis", "action": "round_now"},
    "errand": {"type": "errand_demo"},
    "chat": {"type": "say", "contractor_id": "genesis", "text": "research rainfall records for me",
             "request_id": "seed-chat"},
}


async def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--work", choices=sorted(MESSAGES), required=True)
    parser.add_argument("--after", type=float, default=0.0)
    args = parser.parse_args()
    port = os.environ.get("AGORA_PORT", "")
    if port in ("", "8765"):
        sys.exit("Only a throwaway --fake server: set AGORA_PORT to its port (never the live 8765).")
    home = Path(os.environ["AGORA_HOME"])
    token = (home / "sidecar.token").read_text().strip()
    await asyncio.sleep(args.after)
    async with websockets.connect(f"ws://127.0.0.1:{port}") as socket:
        await socket.send(json.dumps({"type": "auth", "token": token}))
        while json.loads(await socket.recv()).get("type") != "ready":
            pass
        await socket.send(json.dumps(MESSAGES[args.work]))
        if args.work == "chat":
            # The turn answers this socket: kept open until the turn is over.
            while json.loads(await socket.recv()).get("type") not in ("done", "error"):
                pass
        await asyncio.sleep(1.0)


asyncio.run(main())
