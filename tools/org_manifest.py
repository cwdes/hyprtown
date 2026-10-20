"""Prints Genesis' org manifest: every agent in its org, what each can do, and how Genesis reaches it (ask, assign,
threads, walks), generated from the charter, your permission levels, the models and the routes, exactly as Genesis
reads it in its prompt (sidecar/agora_sidecar/org_manifest.py; docs/plans/genesis-harness.md §4.1).

    uv run --project sidecar python tools/org_manifest.py            # the text Genesis reads
    uv run --project sidecar python tools/org_manifest.py --json     # the full cards (A2A agent-card shape)

It reads your levels and model choices from AGORA_HOME (default ~/.agent-agora) and changes nothing.
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "sidecar"))

from agora_sidecar import org_manifest  # noqa: E402
from agora_sidecar.charter import RIGHT_HAND, Charter  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser(description="Print Genesis' org manifest.")
    parser.add_argument("--json", action="store_true", help="the full cards as JSON instead of the text")
    parser.add_argument("--agent", default=RIGHT_HAND, help="whose org (default: genesis)")
    args = parser.parse_args()
    charter = Charter()
    if args.json:
        print(json.dumps(org_manifest.manifest(charter, args.agent), indent=2, ensure_ascii=False))
    else:
        print(org_manifest.text(charter, args.agent) or f"{args.agent} has no org.")


if __name__ == "__main__":
    main()
