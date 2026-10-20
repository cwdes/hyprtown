"""Prints the board's requests to the owner's Claude Code session: what the owner asked Genesis for that no agent may
do, chiefly a change to the Agora server itself (sidecar code, which every agent's tasks are barred from). Genesis
posts each as a board item with `for: "claude_code"`, the owner's own words kept on it (DECISIONS 202).

    uv run --project sidecar python tools/claude_code_requests.py           # the open ones
    uv run --project sidecar python tools/claude_code_requests.py --all     # ended ones too
    uv run --project sidecar python tools/claude_code_requests.py --json

Read-only: it reads AGORA_HOME's board (default ~/.agent-agora/board/items.json) and changes nothing. The owner closes
a request on the Board page once it's done (Stop, with a line saying what was done).
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "sidecar"))

from agora_sidecar.board import CLAUDE_CODE, FOLDER, ITEMS, LIVE  # noqa: E402
from agora_sidecar.store import agora_home  # noqa: E402


def requests(every: bool = False) -> list[dict]:
    path = agora_home() / FOLDER / ITEMS
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    items = data.get("items", []) if isinstance(data, dict) else []
    found = [i for i in items if isinstance(i, dict) and i.get("for") == CLAUDE_CODE
             and (every or i.get("state") in LIVE)]
    return sorted(found, key=lambda i: str(i.get("created_at", "")))


def main() -> None:
    parser = argparse.ArgumentParser(description="Print the board's requests to the owner's Claude Code session.")
    parser.add_argument("--all", action="store_true", help="ended requests too")
    parser.add_argument("--json", action="store_true", help="the items as JSON")
    args = parser.parse_args()
    found = requests(args.all)
    if args.json:
        print(json.dumps(found, indent=2, ensure_ascii=False))
        return
    if not found:
        print("No requests to Claude Code on the board.")
        return
    for item in found:
        print(f"{item.get('id')} ({item.get('state')}, posted {str(item.get('created_at', ''))[:16]} by "
              f"{item.get('poster')}): {item.get('title')}")
        print(f"  Goal: {item.get('goal')}")
        if item.get("owner_words"):
            print(f"  The owner's words: {item['owner_words']}")
        if item.get("done_when"):
            print(f"  Done when: {item['done_when']}")


if __name__ == "__main__":
    main()
