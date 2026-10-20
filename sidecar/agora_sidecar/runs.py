"""Work a contractor carries out, and the helpers it delegates to.

A run is an append-only event log under AGORA_HOME/runs/<id>.jsonl; its current state is
derived from those events and nothing else. Observers (Runs.watch) hear each event emitted while
the server runs, with the run as it now stands, before the world does; startup records are not
told to them. The world draws helpers, their status and their
results from the same snapshots, so a helper appears to work only because an event says it is.

Sources:
- "sample": a scripted run, labelled as a sample everywhere it is shown. It exists so the
  spatial language of delegation can be built and tested before contractors do real work.
- "task": real work the user approved (tasks.py). The same events, emitted as a lead and its
  helpers actually read, edit and check files, plus what it cost, the change it produced
  (review) and what became of it (merge).
"""
from __future__ import annotations

import asyncio
import json
import logging
import os
import secrets
from pathlib import Path
from typing import Awaitable, Callable

Observer = Callable[[dict, dict], None]

from .charter import now
from .store import agora_home, read_log

log = logging.getLogger("agora")

Publish = Callable[[dict], Awaitable[None]]

FINISHED = ("completed", "failed", "cancelled", "interrupted")
SAMPLE_NOTE = "SAMPLE: scripted by the Hyprtown server. No agent produced this, and nothing in the repository changed."


def demo_mode() -> bool:
    """The owner's demo mode (AGORA_DEMO=1): scripted samples allowed beside real work, labelled as samples."""
    return os.environ.get("AGORA_DEMO", "").strip().lower() in ("1", "true", "on", "yes")


def speed() -> float:
    """Tests run the sample script faster; the world only ever sees event order, not timing."""
    return max(float(os.environ.get("AGORA_RUN_SPEED", "1")), 0.01)


# What the lead is doing, in one word the world can show (DECISIONS 167): from the lead's own state and the server's
# words for its step (the details below are all written by this server's code, never a model's). "" when a step says
# nothing more than its state.
PHASES = ("read", "write", "run", "check", "commit", "delegate", "oversee", "wait", "done", "failed")
_PHASE_WORDS = (
    # (the detail starts with, phase): first match wins.
    ("running the checks", "check"), ("running the final checks", "check"), ("running the project's checks", "check"),
    ("reading the check results", "check"),
    ("committing", "commit"), ("moving the delivery", "commit"),
    ("reading what the scripts printed", "run"),
)


def phase_of(state: str, detail: str = "") -> str:
    """The lead's phase from a `lead.state` event: reading or planning, writing, running a script on the project's
    data, running checks, committing, handing out work, watching helpers, waiting on someone."""
    words = " ".join(str(detail or "").split()).lower()
    for start, phase in _PHASE_WORDS:
        if words.startswith(start):
            return phase
    if words.startswith("running ") and words.endswith("on the project's data"):
        return "run"
    return {"working": "write", "reviewing": "read", "delegating": "delegate", "overseeing": "oversee",
            "waiting": "wait", "needs_you": "wait"}.get(state, "")


def apply(snapshot: dict, event: dict) -> dict:
    """Fold one event into a run snapshot. The only place run state changes."""
    kind = event["type"]
    snapshot["updated_at"] = event["at"]
    snapshot["seq"] = event["seq"]
    if kind == "run.started":
        snapshot.update({key: event[key] for key in ("id", "contractor_id", "title", "source")})
        snapshot.update({"status": "running", "started_at": event["at"], "finished_at": None,
                         "lead_state": "delegating", "lead_detail": "", "phase": "delegate", "helpers": [],
                         "artifacts": [],
                         "note": event.get("note", "")})
        for key in ("brief", "budget_usd", "approval_id", "model", "continues", "asked_by", "engine", "project"):
            if key in event:
                snapshot[key] = event[key]
    elif kind == "lead.state":
        snapshot["lead_state"] = event["state"]
        snapshot["lead_detail"] = event.get("detail", "")
        phase = event.get("phase")
        snapshot["phase"] = phase if phase in PHASES else phase_of(event["state"], snapshot["lead_detail"])
    elif kind == "run.workspace":
        snapshot["branch"] = event["branch"]
        snapshot["base"] = event["base"]
        if event.get("started_on"):
            snapshot["started_on"] = event["started_on"]  # the user's branch it started from
    elif kind == "run.usage":
        snapshot["usage"] = event["usage"]
    elif kind == "run.review":
        snapshot["review"] = event["review"]
    elif kind == "run.merge":
        snapshot["merge"] = event["merge"]
    elif kind == "run.detail":  # what became of a finished run's work, e.g. kept after a restart
        snapshot["detail"] = event["detail"]
    elif kind == "run.web":  # what a desk's run read on the web so far (lab_tasks.read_web, DECISIONS 214)
        snapshot["web"] = event["web"]
    elif kind == "run.checks":  # a run of the sandboxed checks finished (tasks.py)
        snapshot["checks"] = event["checks"]
    elif kind == "genesis.checkin":  # Genesis' note at a milestone (checkins.py)
        snapshot.setdefault("checkins", []).append({"milestone": event["milestone"], "note": event.get("note", ""),
                                                    "usd": event.get("usd", 0.0), "skipped": event.get("skipped", ""),
                                                    "at": event["at"]})
    elif kind == "question":  # the lead asked Genesis (questions.py): each question's latest state
        entry = {key: event.get(key) for key in ("question_id", "status", "text", "options", "decision", "answer",
                                                  "closed_reason")}
        questions = snapshot.setdefault("questions", [])
        index = next((i for i, question in enumerate(questions)
                      if question["question_id"] == entry["question_id"]), None)
        if index is None:
            questions.append(entry)
        else:
            questions[index] = entry
    elif kind == "helper.spawned":
        snapshot["helpers"].append({"id": event["helper_id"], "role": event["role"], "label": event["label"],
                                    "bench": event["bench"], "state": "arriving", "detail": event.get("detail", "")})
    elif kind == "helper.state":
        for helper in snapshot["helpers"]:
            if helper["id"] == event["helper_id"]:
                helper["state"] = event["state"]
                helper["detail"] = event.get("detail", "")
    elif kind == "artifact.created":
        snapshot["artifacts"].append({key: event[key] for key in ("id", "helper_id", "kind", "title", "body")})
    elif kind == "run.finished":
        snapshot["status"] = event["status"]
        snapshot["finished_at"] = event["at"]
        snapshot["lead_state"] = "idle"
        # Cancelled by the owner is neither done nor failed: the run just stops.
        snapshot["phase"] = {"completed": "done", "failed": "failed", "interrupted": "failed"}.get(event["status"], "")
        snapshot["detail"] = event.get("detail", "")
        for helper in snapshot["helpers"]:
            if helper["state"] not in ("done", "failed", "gone"):
                helper["state"] = "gone"
    return snapshot


class Runs:
    def __init__(self, publish: Publish, demo: bool = True):
        self.publish = publish
        # Sample runs only in a demo (the offline test server, or AGORA_DEMO=1; demo_mode()): otherwise none can be
        # started and the ones on disk aren't loaded, so they never show among the owner's real work (DECISIONS 159).
        self.demo = demo
        self.folder = agora_home() / "runs"
        self.folder.mkdir(parents=True, exist_ok=True)
        self.snapshots: dict[str, dict] = {}
        self.tasks: dict[str, asyncio.Task] = {}
        # Runs the user asked to cancel. Any other cancellation is the Agora server stopping (Ctrl+C), and a
        # task stopped that way keeps its work for the next start (TaskRunner.recover).
        self.cancelling: set[str] = set()
        # Called with (snapshot, event) for every emitted event, before the world hears of it (checkins.py).
        self.observers: list[Observer] = []
        for path in sorted(self.folder.glob("*.jsonl")):
            snapshot = self.replay(path)
            if snapshot.get("source") == "sample" and not demo:
                continue  # kept on disk, never among the owner's real work
            if snapshot.get("id") != path.stem or "status" not in snapshot:
                log.warning("run log %s has no usable start; it is not shown", path.name)
                continue
            if snapshot.get("status") == "running":
                # The process that was driving it is gone; say so rather than show frozen work.
                self._append(snapshot, {"type": "run.finished", "status": "interrupted",
                                        "detail": "The Hyprtown server stopped while this run was in progress."})
            self.snapshots[snapshot["id"]] = snapshot

    def replay(self, path: Path) -> dict:
        """The run as its log tells it. A torn line is set aside (store.read_log); an event that doesn't fit the
        run is skipped."""
        snapshot: dict = {}
        for event in read_log(path, lambda event: isinstance(event, dict) and isinstance(event.get("type"), str)):
            try:
                apply(snapshot, event)
            except (KeyError, TypeError, ValueError, AttributeError):
                log.warning("skipped an event in %s that doesn't fit the run", path.name)
        return snapshot

    def _stamp(self, snapshot: dict, event: dict) -> dict:
        """Write one event to the run's log, as stamped (seq, at), fold it in, and return it as written."""
        event = {"seq": snapshot.get("seq", 0) + 1, "at": now(), **event}
        with (self.folder / f"{snapshot.get('id', event.get('id'))}.jsonl").open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(event, ensure_ascii=False) + "\n")
        apply(snapshot, event)
        return event

    def _append(self, snapshot: dict, event: dict) -> dict:
        self._stamp(snapshot, event)
        return snapshot

    def watch(self, observer: Observer) -> None:
        """Hear every emitted event, with the run as it now stands, before the world does. An observer must not wait;
        one that raises is logged and the others, and the world, still hear the event."""
        self.observers.append(observer)

    async def emit(self, snapshot: dict, event: dict) -> None:
        stamped = self._stamp(snapshot, event)
        for observer in list(self.observers):
            try:
                observer(snapshot, stamped)
            except Exception:
                log.exception("a run observer failed")
        await self.publish({"type": "run", **snapshot})

    def record(self, snapshot: dict, event: dict) -> dict:
        """Append an event without telling the world: for the server's start, before any world connects."""
        return self._append(snapshot, event)

    def recent(self, limit: int = 10) -> list[dict]:
        ordered = sorted(self.snapshots.values(), key=lambda run: run.get("started_at", ""), reverse=True)
        return ordered[:limit]

    def active_for(self, contractor_id: str) -> dict | None:
        return next((run for run in self.snapshots.values()
                     if run["contractor_id"] == contractor_id and run["status"] == "running"), None)

    def active_count(self, contractor_id: str) -> int:
        """How many of this contractor's runs are working now (several may, concurrency.max_parallel)."""
        return sum(1 for run in self.snapshots.values()
                   if run.get("contractor_id") == contractor_id and run.get("status") == "running")

    async def begin(self, contractor_id: str, source: str, title: str, note: str = "", **fields) -> dict:
        """Open a run; the caller drives it by emitting events."""
        snapshot: dict = {}
        run_id = "run_" + secrets.token_hex(4)
        snapshot["id"] = run_id
        self.snapshots[run_id] = snapshot
        await self.emit(snapshot, {"type": "run.started", "id": run_id, "contractor_id": contractor_id,
                                   "source": source, "title": title, "note": note, **fields})
        return snapshot

    async def start_sample(self, contractor_id: str, benches: int, fail: bool = False) -> dict:
        if not self.demo:
            raise ValueError("Sample runs are only for a demo (AGORA_DEMO=1) or the offline test server, so they never "
                             "show among your real work.")
        if contractor_id == "lab":
            # The Lab lead's phases (DECISIONS 167): no helpers, the steps a Lab task's run reports, in order.
            if self.active_for(contractor_id):
                raise ValueError("A run is already in progress here.")
            snapshot = await self.begin(contractor_id, "sample", "Sample: run the risk screens again", SAMPLE_NOTE)
            self.tasks[snapshot["id"]] = asyncio.create_task(self._lab_sample_script(snapshot, fail))
            return snapshot
        if benches < 1:
            raise ValueError("This contractor has no workbenches for helpers.")
        if self.active_for(contractor_id):
            raise ValueError("A run is already in progress here.")
        snapshot = await self.begin(contractor_id, "sample", "Sample: add a fountain to the court", SAMPLE_NOTE)
        self.tasks[snapshot["id"]] = asyncio.create_task(self._sample_script(snapshot, min(benches, 3)))
        return snapshot

    async def cancel(self, run_id: str) -> None:
        snapshot = self.snapshots.get(run_id)
        if not snapshot or snapshot["status"] != "running":
            return
        task = self.tasks.pop(run_id, None)
        if task:
            self.cancelling.add(run_id)
            task.cancel()
        await self.emit(snapshot, {"type": "run.finished", "status": "cancelled", "detail": "Cancelled by you."})

    async def _sample_script(self, run: dict, benches: int) -> None:
        async def wait(seconds: float) -> None:
            await asyncio.sleep(seconds / speed())

        async def helper(helper_id: str, state: str, detail: str) -> None:
            await self.emit(run, {"type": "helper.state", "helper_id": helper_id, "state": state, "detail": detail})

        roles = [("architect", "Architect", "Walking to the drafting bench"),
                 ("mason", "Mason", "Walking to the build bench"),
                 ("reviewer", "Reviewer", "Walking to the review bench")][:benches]
        try:
            await wait(2.0)
            for index, (role, label, detail) in enumerate(roles):
                await self.emit(run, {"type": "helper.spawned", "helper_id": f"h{index + 1}", "role": role,
                                      "label": label, "bench": index, "detail": detail})
                await wait(0.9)
            await self.emit(run, {"type": "lead.state", "state": "overseeing"})
            await wait(10.5)
            await helper("h1", "thinking", "Reading the court layout")
            if benches > 1:
                await helper("h2", "waiting", "Waiting for the plan")
            if benches > 2:
                await helper("h3", "waiting", "Waiting for a change to review")
            await wait(6.0)
            await helper("h1", "working", "Drafting the fountain plan")
            await wait(6.0)
            await self._finish_helper(run, "h1", "plan", "Fountain plan",
                                      "1. Place a round basin at the medallion's north edge.\n"
                                      "2. Reuse the water shader from the channel.\n3. Keep the walk to Genesis clear.")
            if benches > 1:
                await helper("h2", "thinking", "Reading the plan")
                await wait(4.0)
                await helper("h2", "working", "Editing scripts/environment_builder.gd")
                await wait(6.0)
                await helper("h2", "working", "Running the smoke test")
                await wait(5.0)
                await self._finish_helper(run, "h2", "diff", "Proposed change",
                                          "+ static func fountain(court: Node3D) -> void:\n"
                                          "+     var basin := group(court, \"Fountain\", Vector3(0, 0, -3.2))\n"
                                          "+     ...\n\nSmoke test: (sample, not run)")
            if benches > 2:
                await helper("h3", "thinking", "Reading the change")
                await wait(4.0)
                await helper("h3", "working", "Checking the change against the charter")
                await wait(5.0)
                await self._finish_helper(run, "h3", "review", "Review notes",
                                          "Touches only the environment recipe. No charter, server or approval code.\n"
                                          "Would need your approval to merge.")
            await self.emit(run, {"type": "lead.state", "state": "reviewing"})
            # Leave time for the last helper to carry its result back before the run closes.
            await wait(18.0)
            await self.emit(run, {"type": "run.finished", "status": "completed",
                                  "detail": "Sample finished. In a real run this is where you would review the change."})
        except asyncio.CancelledError:
            pass
        finally:
            self.tasks.pop(run["id"], None)

    async def _lab_sample_script(self, run: dict, fail: bool) -> None:
        """A Lab task's steps as its real runs report them (lab_tasks.py, claude_code.py), scripted and labelled SAMPLE:
        reading the work order and a dashboard file, running a script on the project's data, the checks, committing;
        `fail` ends it failed after the checks instead."""
        steps = [("reviewing", "Reading the work order", 6.0),
                 ("reviewing", "Reading outputs/dashboard/checks.csv", 9.0),
                 ("working", "Editing scripts/flag_screens.py", 6.0),
                 ("working", "Running flag_screens.py on the project's data", 10.0),
                 ("reviewing", "Reading what the scripts printed", 6.0),
                 ("overseeing", "Running the project's checks", 8.0),
                 ("reviewing", "Reading the check results", 4.0)]
        if not fail:
            steps.append(("reviewing", "Committing the change", 5.0))
        try:
            for state, detail, seconds in steps:
                await self.emit(run, {"type": "lead.state", "state": state, "detail": detail})
                await asyncio.sleep(seconds / speed())
            if fail:
                await self.emit(run, {"type": "run.finished", "status": "failed",
                                      "detail": "Sample: the project's checks failed. Nothing changed."})
            else:
                await self.emit(run, {"type": "run.finished", "status": "completed",
                                      "detail": "Sample finished. Nothing in the project changed."})
        except asyncio.CancelledError:
            pass
        finally:
            self.tasks.pop(run["id"], None)

    async def _finish_helper(self, run: dict, helper_id: str, kind: str, title: str, body: str) -> None:
        await self.emit(run, {"type": "helper.state", "helper_id": helper_id, "state": "done", "detail": title})
        await self.emit(run, {"type": "artifact.created", "id": f"{run['id']}-{helper_id}", "helper_id": helper_id,
                              "kind": kind, "title": title, "body": f"{SAMPLE_NOTE}\n\n{body}"})
        await asyncio.sleep(1.5 / speed())
        await self.emit(run, {"type": "helper.state", "helper_id": helper_id, "state": "returning",
                              "detail": f"Bringing the {title.lower()} to the lead"})
        # The world walks the helper back; the server does not pretend to know when it arrives.
        asyncio.get_running_loop().call_later(16.0 / speed(), lambda: asyncio.ensure_future(
            self._leave(run, helper_id)))

    async def _leave(self, run: dict, helper_id: str) -> None:
        for helper in run.get("helpers", []):
            if helper["id"] == helper_id and helper["state"] == "returning":
                await self.emit(run, {"type": "helper.state", "helper_id": helper_id, "state": "gone", "detail": ""})
