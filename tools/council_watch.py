"""Convenes the owner's council on a throwaway Agora server and follows the session to its outcome, printing each line
as the world would say it (DECISIONS 192): who speaks where (the table, the reading spot, a side conversation), what
the readers are reading, the groups, the cost, and the outcome with its sources. It refuses the live server's port
(8765): this is for a --fake server or a throwaway home.

    AGORA_HOME=<the server's home> AGORA_PORT=<its port> uv run --project sidecar python tools/council_watch.py \
        --question "…" [--join "words"] [--json out.json]

--join says the words in the first side conversation, as the owner walking up to it would (the world sends the group
the owner stands by). --json writes the whole session record when it ends.
"""
import argparse
import asyncio
import json
import os
import sys
import time
from pathlib import Path

import websockets


def stamp(started: float) -> str:
    seconds = int(time.monotonic() - started)
    return f"{seconds // 60:02d}:{seconds % 60:02d}"


async def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--question", default="")
    parser.add_argument("--from-record", default="", help="ask the question of an earlier session's record (read only)")
    parser.add_argument("--join", default="")
    parser.add_argument("--json", default="")
    args = parser.parse_args()
    if args.from_record:
        args.question = json.loads(Path(args.from_record).read_text())["question"]
    if not args.question:
        sys.exit("Give --question or --from-record.")
    port = os.environ.get("AGORA_PORT", "")
    if port in ("", "8765"):
        sys.exit("Only a throwaway server: set AGORA_PORT to its port (never the live 8765).")
    home = Path(os.environ["AGORA_HOME"])
    if home.resolve() == (Path.home() / ".agent-agora").resolve():
        sys.exit("Only a throwaway home: never the owner's ~/.agent-agora.")
    token = (home / "sidecar.token").read_text().strip()
    started = time.monotonic()
    async with websockets.connect(f"ws://127.0.0.1:{port}", max_size=None) as socket:
        await socket.send(json.dumps({"type": "auth", "token": token}))
        while json.loads(await socket.recv()).get("type") != "ready":
            pass
        await socket.send(json.dumps({"type": "council", "action": "start", "question": args.question}))
        session, doing, joined, phase = "", {}, False, ""
        while True:
            message = json.loads(await socket.recv())
            kind = message.get("type")
            if kind == "council_note" and message.get("error"):
                sys.exit(message.get("text"))
            if kind == "council_line":
                place = message.get("place", "table")
                print(f"[{stamp(started)}] ({place}) {message['name']} — {message['kind']}: {message['text']}\n",
                      flush=True)
                if args.join and not joined and place.startswith("g"):
                    joined = True
                    await socket.send(json.dumps({"type": "council", "action": "interject", "id": message["id"],
                                                  "text": args.join, "group": place}))
            elif kind == "council":
                live = next((s for s in message.get("sessions", []) if s["id"] == (session or message.get("live"))), None)
                if live is None:
                    continue
                session = live["id"]
                if live["phase"] != phase:
                    phase = live["phase"]
                    print(f"[{stamp(started)}] === {phase} (${live['usd']:.2f} so far) ===", flush=True)
                for task in live.get("research", []):
                    if task.get("doing") and doing.get(task["id"]) != task["doing"]:
                        doing[task["id"]] = task["doing"]
                        print(f"[{stamp(started)}] (reading) {live['names'][task['who']]}: {task['doing']}", flush=True)
                if live["status"] in ("closed", "stopped"):
                    await socket.send(json.dumps({"type": "council", "action": "session", "id": session}))
            elif kind == "council_session" and message.get("id") == session:
                print(f"[{stamp(started)}] ended: {message.get('stop_reason')} · ${message.get('usd', 0):.2f} · "
                      f"{message.get('speeches')} speeches · {len(message.get('evidence', []))} sources", flush=True)
                print(json.dumps(message.get("outcome"), indent=1, ensure_ascii=False), flush=True)
                if args.json:
                    Path(args.json).write_text(json.dumps(message, indent=1, ensure_ascii=False))
                return


asyncio.run(main())
