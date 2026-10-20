"""Seed a throwaway Agora home with an evening of made-up records, for pictures of what the world shows of them (the
coming-back toast and the Since page, the agent screen in the Mason's hall) against an offline test server. Run it on a fresh home BEFORE starting the server there, then start it with --fake:

    export AGORA_HOME=~/.cache/agora-thesis-1/home AGORA_PORT=8797
    uv run --project sidecar python tools/seed_thesis_demo.py [--pictures=DIR]
    uv run --project sidecar agora-sidecar --fake

--pictures=DIR (a folder with before-1.jpg and after-1.jpg, say two renders of the jetty) gives the newest task's change
before-and-after pictures as a real review's sandboxed renders would be recorded (the agent screen in Builder's hall
shows them, DECISIONS 123); without it that run has no pictures, and the screen says "No preview yet".

Never point it at your real home (~/.agent-agora): it refuses one that has conversations in it. Everything it writes is
demo data, and the world shows it as such: an offline test server's records are drawn in chalk and say SAMPLE
(scripts/provenance.gd).

What it writes, relative to now: a world last here five hours ago; Builder's three tasks (one failed, one finished and
waiting for your review, one reviewed and then merged after a long quiet), their run logs as runs.py writes them; the
approvals they filed; Genesis' decided proposal; and half an hour when the server was off.
"""
from __future__ import annotations

import json
import os
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

NOW = datetime.now(timezone.utc).replace(microsecond=0)


def at(minutes_ago: float) -> str:
    return (NOW - timedelta(minutes=minutes_ago)).isoformat(timespec="seconds")


def write(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def run_log(home: Path, run_id: str, title: str, events: list[tuple[float, dict]]) -> None:
    lines = []
    for seq, (ago, event) in enumerate(events, start=1):
        if event["type"] == "run.started":
            event = {"id": run_id, "contractor_id": "builder", "source": "task", "title": title, "note": "",
                     "brief": title, "budget_usd": 2.0, **event}
        lines.append(json.dumps({"seq": seq, "at": at(ago), **event}, ensure_ascii=False))
    path = home / "runs" / f"{run_id}.jsonl"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def usage(spent: float) -> dict:
    return {"type": "run.usage", "usage": {"spent_usd": spent, "budget_usd": 2.0, "calls": 12}}


def helper(helper_id: str, label: str, bench: int, detail: str) -> dict:
    return {"type": "helper.spawned", "helper_id": helper_id, "role": label.lower(), "label": label, "bench": bench,
            "detail": detail}


def checks(passed: bool, final: bool, steps: list[tuple[str, bool]]) -> dict:
    return {"type": "run.checks", "checks": {"passed": passed, "fake": True, "final": final,
                                             "steps": [{"name": name, "passed": ok, "seconds": 41, "summary": ""}
                                                       for name, ok in steps]}}


# The newest task's change, as a diff of the repository would show it (demo: it was never a commit anywhere).
LAMPS_DIFF = """diff --git a/scripts/nordic/grants.gd b/scripts/nordic/grants.gd
index 3f1c2aa..9c2e41f 100644
--- a/scripts/nordic/grants.gd
+++ b/scripts/nordic/grants.gd
@@ -212,9 +212,14 @@ static func jetty(parent: Node3D, sample: bool) -> void:
 \tvar posts := JETTY_POSTS
 \tfor index in posts.size():
 \t\tvar post := posts[index]
-\t\tvar lamp := OmniLight3D.new()
-\t\tlamp.light_color = Color(0.92, 0.94, 1.0)
-\t\tlamp.omni_range = 3.0
+\t\t# Warm amber, like the hall's bench lamps (asked of Genesis, answered "like the hall").
+\t\tvar lamp := OmniLight3D.new()
+\t\tlamp.light_color = Color(1.0, 0.68, 0.36)
+\t\tlamp.light_energy = 0.9
+\t\tlamp.omni_range = 4.2
+\t\tlamp.omni_attenuation = 1.6
 \t\tlamp.position = post + Vector3(0, 1.35, 0)
 \t\tparent.add_child(lamp)
+\t\tKit.glow_cap(parent, post + Vector3(0, 1.3, 0), Color(1.0, 0.7, 0.4))

diff --git a/tests/nordic_test.gd b/tests/nordic_test.gd
index 11ab0e2..77f0c31 100644
--- a/tests/nordic_test.gd
+++ b/tests/nordic_test.gd
@@ -488,6 +488,8 @@ func jetty_grant() -> void:
 \tassert(lamps.size() == 2, "Two lamps on the jetty's posts.")
+\tfor lamp: OmniLight3D in lamps:
+\t\tassert(lamp.light_color.r > lamp.light_color.b, "Warm, like the hall's.")
"""


def main() -> int:
    pictures = next((arg.split("=", 1)[1] for arg in sys.argv[1:] if arg.startswith("--pictures=")), "")
    home = Path(os.environ.get("AGORA_HOME", "")).expanduser()
    if not str(home) or home.resolve() == (Path.home() / ".agent-agora").resolve():
        print("Set AGORA_HOME to a throwaway folder; this never seeds your real home.", file=sys.stderr)
        return 2
    if (home / "contractors").exists():
        print(f"{home} already has conversations in it; seed a fresh home.", file=sys.stderr)
        return 2
    home.mkdir(parents=True, exist_ok=True)

    # Builder's failed task.
    run_log(home, "run_c0ffee01", "Handrail on the cliff stair", [
        (290, {"type": "run.started"}),
        (289, helper("h1", "Stairs", 0, "Reading scripts/nordic/cliff.gd")),
        (286, {"type": "helper.state", "helper_id": "h1", "state": "working", "detail": "Editing scripts/nordic/cliff.gd"}),
        (281, checks(False, False, [("godot tests", False), ("walk probe", False)])),
        (275, checks(False, False, [("godot tests", True), ("walk probe", False)])),
        (271, usage(0.58)),
        (270, {"type": "run.finished", "status": "failed",
               "detail": "The walk probe still failed after several attempts: the handrail blocks the landing."}),
    ])
    # Builder's task that waits for your review.
    run_log(home, "run_f0661e02", "Mist over the falls at dusk", [
        (280, {"type": "run.started"}),
        (279, helper("h1", "Atmosphere", 0, "Reading scripts/nordic/mist.gd")),
        (278, helper("h2", "Light", 1, "Reading scripts/nordic/light.gd")),
        (276, {"type": "genesis.checkin", "milestone": "started", "note": "Two helpers, a small change to the mist.",
               "usd": 0.002}),
        (262, checks(True, True, [("godot tests", True), ("walk probe", True), ("Nordic views", True)])),
        (261, {"type": "artifact.created", "id": "run_f0661e02-a1", "helper_id": "", "kind": "diff", "title": "Change",
               "body": "(demo)"}),
        (260, usage(0.44)),
        (260, {"type": "run.review", "review": {"sha": "5be1a0d", "summary": "Thinner mist over the falls at dusk."}}),
        (259, {"type": "run.finished", "status": "completed", "detail": "Waiting for your review in Approvals."}),
    ])
    # Builder's task reviewed, then merged after a long quiet: the newest, the one the hall's rail shows.
    run_log(home, "run_1a3b5c03", "Warmer lamps on the jetty", [
        (180, {"type": "run.started"}),
        (180, {"type": "run.workspace", "branch": "agora/run_1a3b5c03", "base": "a7e2291"}),
        (179, helper("h1", "Lighting", 0, "Reading scripts/nordic/grants.gd")),
        (178.5, {"type": "helper.state", "helper_id": "h1", "state": "working", "detail": "Editing the lamps"}),
        (178, helper("h2", "Tests", 1, "Reading tests/nordic_test.gd")),
        (176, {"type": "genesis.checkin", "milestone": "started", "note": "Small and on track.", "usd": 0.002}),
        (173, {"type": "question", "question_id": "q_9f1", "status": "asked",
               "text": "Warm amber like the hall, or the deck lanterns' white?"}),
        (171, {"type": "question", "question_id": "q_9f1", "status": "answered",
               "text": "Warm amber like the hall, or the deck lanterns' white?",
               "answer": {"text": "Like the hall", "by": "genesis"}}),
        (168, {"type": "helper.state", "helper_id": "h2", "state": "working", "detail": "Running the checks"}),
        (166, checks(False, False, [("godot tests", False)])),
        (163, {"type": "helper.state", "helper_id": "h1", "state": "working", "detail": "Fixing the lamp's range"}),
        (160, checks(True, True, [("godot tests", True), ("walk probe", True)])),
        (159, {"type": "artifact.created", "id": "run_1a3b5c03-a1", "helper_id": "", "kind": "diff", "title": "Change",
               "body": LAMPS_DIFF}),
        *([(158.6, {"type": "artifact.created", "id": "run_1a3b5c03-a2", "helper_id": "", "kind": "pictures",
                    "title": "Before and after", "body": json.dumps({"pairs": [
                        {"view": "view:ref_06_jetty", "before": "review/before-1.jpg", "after": "review/after-1.jpg"}]})})]
          if pictures else []),
        (158, usage(0.31)),
        (158, {"type": "run.review", "review": {"sha": "9c2e41f", "branch": "agora/run_1a3b5c03", "base": "a7e2291",
                                                "summary": "Two warm lamps on the jetty's posts.",
                                                "stat": {"files": ["scripts/nordic/grants.gd", "tests/nordic_test.gd"],
                                                         "added": 9, "removed": 3}}}),
        (157.5, {"type": "genesis.checkin", "milestone": "review", "note": "Ready; it touches only the jetty.",
                 "usd": 0.002}),
        (157, {"type": "run.finished", "status": "completed", "detail": "Waiting for your review in Approvals."}),
        (32, {"type": "run.merge", "merge": {"status": "merged", "baking": True, "into": "main",
                                             "detail": "Merged into main. Building the world with it."}}),
        (31, {"type": "run.merge", "merge": {"status": "merged", "baking": False, "baked": True, "into": "main",
                                             "detail": "Merged into main. Your world can load it now."}}),
    ])
    if pictures:
        review = home / "runs" / "run_1a3b5c03" / "review"
        review.mkdir(parents=True, exist_ok=True)
        for name in ("before-1.jpg", "after-1.jpg"):
            (review / name).write_bytes((Path(pictures) / name).read_bytes())
    write(home / "approvals.json", [
        {"id": "apr_demo0001", "kind": "task.merge", "requested_by": "builder", "requested_at": at(260),
         "status": "pending", "summary": "Merge Builder's change: Mist over the falls at dusk",
         "payload": {"run_id": "run_f0661e02", "title": "Mist over the falls at dusk", "branch": "agora/run_f0661e02",
                     "sha": "5be1a0d", "base": "a7e2291", "summary": "Thinner mist over the falls at dusk."}},
        {"id": "apr_demo0002", "kind": "task.merge", "requested_by": "builder", "requested_at": at(158),
         "status": "approved", "decided_at": at(33), "decided_by": "you",
         "summary": "Merge Builder's change: Warmer lamps on the jetty",
         "payload": {"run_id": "run_1a3b5c03", "title": "Warmer lamps on the jetty", "branch": "agora/run_1a3b5c03",
                     "sha": "9c2e41f", "base": "a7e2291"}},
        {"id": "apr_demo0003", "kind": "contractors.create", "requested_by": "genesis", "requested_at": at(240),
         "status": "rejected", "decided_at": at(120), "decided_by": "you",
         "summary": "Create Coach: plans workouts and keeps the training log",
         "payload": {"name": "Coach", "role": "Training coach"}},
    ])
    # A world was last here five hours ago; the server was off for half an hour in between, and stopped cleanly a
    # moment ago (so starting it now adds no gap of its own).
    write(home / "presence.json", {
        "server": {"started_at": at(300), "beat_at": at(0.1), "stopped_at": at(0.1)},
        "world": {"here": False, "seen_at": at(300)},
        "gaps": [{"from": at(230), "to": at(200), "kind": "stopped"}],
    })
    print(f"Seeded {home} with an evening of demo records (three tasks, three requests, a gap).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
