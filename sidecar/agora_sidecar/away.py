"""While you were away: when a world was last connected, when the Agora server itself was off, and what the records say
happened in between. Built from the records alone: no model runs and nothing costs anything.

AGORA_HOME/presence.json, which only this module writes:

    server  {started_at, beat_at, stopped_at}   this server's start, its heartbeat (at most once a minute) and its
                                                stop (Ctrl+C, or a signal telling it to stop; null while it runs, and
                                                when it ended without one)
    world   {here, seen_at}                     whether a world is connected, and when one last was: its connecting,
                                                each heartbeat while one stays, the last one leaving, or the server
                                                stopping while one was connected
    gaps    [{from, to, kind}]                  when no Agora server ran: "stopped" (from its stop), "lost" (it ended
                                                without one, a crash, a forced kill or the Mac losing power: from its
                                                last heartbeat, so up to a minute early), or "paused" (this server was
                                                running but its heartbeat came late, as when the Mac sleeps)

When a world connects and no other is connected, digest() tells it what happened since a world was last here; and when
the owner comes back to a world that stayed open, after being away (relay.py's own reading, at least MIN_AWAY), back()
tells it what happened since their last input there (`reason` "closed" or "idle"; DECISIONS 258). Either way, from:
- runs/<id>.jsonl: real tasks (never the labelled sample) that started, ended (finished, failed, cancelled or were
  interrupted), went to review or were merged in the window, and what they spent there (their run.usage events);
- approvals.json: requests that arrived or were decided in the window, and how many wait now;
- questions.json: questions up the org chart that Genesis brought to you (questions.py, triage "to_user"), when one
  reached you or you answered it in the window, and whether it still waits; questions Genesis settled itself are on
  their runs' Work tabs, not here;
- contractors/<id>/usage.jsonl: what conversations cost in the window (spend.between());
- genesis_calls.jsonl: what Genesis' check-ins and questions cost in the window (oversight.between());
- the gaps above that overlap the window;
- jobs.json: one row per request whose job changed in the window (`jobs`), its answer first (the first sentence of what
  it found; a private lane's counts only), its one status (jobs.status_of) and repeat attempts folded into it, as Work's
  Came back folds them (scripts/ui/pages/work.gd); the items above that belong to a listed job say so (`job_id`);
- health first (`health`), from records that already exist: Claude Code couldn't run (the runs that ended on it, and
  the server's last check of it), the Agora server was off or paused (the gaps), work waited on the Claude plan's usage
  limit (jobs' runs it cut off, the Mason's runs it stopped, jobs paused on it now), the phone couldn't be reached
  (relay.py's own status, read only).
When nothing happened there is no digest, and the world is sent nothing.
"""
from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import signal
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable, Iterable

from . import jobs as job_records
from . import oversight, reports, spend
from .store import agora_home, write_json

log = logging.getLogger("agora")

PRESENCE = "presence.json"
HEARTBEAT = 60.0  # seconds between heartbeats
MIN_GAP = 120.0  # off for less than this is a restart, not the server being off
KEEP_GAPS = 100
MAX_ITEMS = 50  # the newest items a digest carries; any older ones are only counted ("more")
# Asked to stop by the system or the terminal (logging out, a closed terminal window, `kill`): a stop, not a loss.
STOP_SIGNALS = ("SIGTERM", "SIGHUP")
DETAIL = 240
ORDER = {"run": 0, "approval": 1, "report": 1, "question": 2, "round": 4, "item": 5}  # at the same moment, a task before the review it asks for


def utc_now() -> datetime:
    return datetime.now(timezone.utc).replace(microsecond=0)


def parse(value: object) -> datetime | None:
    """A time from a record (ISO 8601, as charter.now() writes them), or None. A time without a zone is UTC."""
    if not isinstance(value, str) or not value:
        return None
    try:
        at = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return at if at.tzinfo else at.replace(tzinfo=timezone.utc)


def iso(at: datetime) -> str:
    return at.astimezone(timezone.utc).isoformat(timespec="seconds")


class Presence:
    """presence.json, kept in memory and written whenever it changes."""

    def __init__(self, clock: Callable[[], datetime] = utc_now) -> None:
        self.path = agora_home() / PRESENCE
        self.clock = clock
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            data = {}
        self.data: dict = data if isinstance(data, dict) else {}

    def _save(self) -> None:
        try:
            write_json(self.path, self.data)
        except OSError:  # a full disk: the server goes on; only what "away" can say suffers
            log.exception("could not record presence")

    def _part(self, name: str) -> dict:
        part = self.data.get(name)
        if not isinstance(part, dict):
            part = self.data[name] = {}
        return part

    def gaps(self) -> list[dict]:
        gaps = self.data.get("gaps")
        return [gap for gap in gaps if isinstance(gap, dict)] if isinstance(gaps, list) else []

    def _gap(self, start: datetime, end: datetime, kind: str) -> dict | None:
        if (end - start).total_seconds() < MIN_GAP:
            return None
        gap = {"from": iso(start), "to": iso(end), "kind": kind}
        self.data["gaps"] = (self.gaps() + [gap])[-KEEP_GAPS:]
        log.info("the Hyprtown server was %s from %s to %s", "paused" if kind == "paused" else "off", gap["from"], gap["to"])
        return gap

    def start(self) -> dict | None:
        """This server starts: since the last one's clean stop, or its last heartbeat, no server ran. No world is here
        yet; one that was connected when the last server stopped without a word left at its last heartbeat."""
        now = self.clock()
        last = self._part("server")
        stopped, beat = parse(last.get("stopped_at")), parse(last.get("beat_at"))
        gap = None
        if stopped:
            gap = self._gap(stopped, now, "stopped")
        elif beat:
            gap = self._gap(beat, now, "lost")
        self.data["server"] = {"started_at": iso(now), "beat_at": iso(now), "stopped_at": None}
        self._part("world")["here"] = False
        self._save()
        return gap

    def beat(self, world_here: bool) -> dict | None:
        """The heartbeat. One that comes much later than due means this server did not run meanwhile (the Mac slept)."""
        now = self.clock()
        server = self._part("server")
        last = parse(server.get("beat_at"))
        gap = self._gap(last, now, "paused") if last and (now - last).total_seconds() >= HEARTBEAT + MIN_GAP else None
        server["beat_at"] = iso(now)
        if world_here:
            self._part("world")["seen_at"] = iso(now)
        self._save()
        return gap

    def stop(self, world_here: bool) -> None:
        now = self.clock()
        server = self._part("server")
        server["beat_at"] = server["stopped_at"] = iso(now)
        if world_here:
            self.data["world"] = {"here": False, "seen_at": iso(now)}
        self._save()

    def arrived(self) -> datetime | None:
        """A world connected while no other was: when one was last here (None when this home has never seen one)."""
        since = parse(self._part("world").get("seen_at"))
        self.data["world"] = {"here": True, "seen_at": iso(self.clock())}
        self._save()
        return since

    def left(self) -> None:
        """The last world disconnected."""
        self.data["world"] = {"here": False, "seen_at": iso(self.clock())}
        self._save()

    def gaps_between(self, since: datetime, until: datetime) -> list[dict]:
        """The gaps that overlap the window, starting no earlier than it: the server recorded `since` itself."""
        found = []
        for gap in self.gaps():
            start, end = parse(gap.get("from")), parse(gap.get("to"))
            if start is None or end is None or end <= since or start >= until:
                continue
            found.append({"from": iso(max(start, since)), "to": iso(end), "kind": str(gap.get("kind") or "stopped")})
        return found


# ---- the digest: what the records say happened in a window ----------------------------------------------------------

def events_of(path: Path) -> list[dict]:
    """A run's events, read only. A line that doesn't parse is skipped (the server sets it aside when it starts)."""
    try:
        data = path.read_bytes()
    except OSError:
        return []
    events = []
    for raw in data.splitlines():
        try:
            event = json.loads(raw)
        except ValueError:
            continue
        if isinstance(event, dict) and isinstance(event.get("type"), str):
            events.append(event)
    return events


def inside(at: datetime | None, since: datetime, until: datetime) -> bool:
    """In the window: after `since` (what happened in the second a world left, it saw) and up to `until`."""
    return at is not None and since < at <= until


def short(text: object, limit: int = DETAIL) -> str:
    text = " ".join(str(text or "").split())
    return text if len(text) <= limit else text[:limit - 1].rstrip() + "…"


def run_item(run: dict, events: list[dict], since: datetime, until: datetime) -> dict | None:
    """A real task that did something in the window: started, ended, went to review, merged, or just worked on."""
    timed = [(parse(event.get("at")), event) for event in events]
    window = [(at, event) for at, event in timed if inside(at, since, until)]
    if not window:
        return None
    spent_before = spent_by_end = 0.0
    for at, event in timed:
        if event["type"] != "run.usage" or at is None or at > until:
            continue
        usage = event.get("usage") if isinstance(event.get("usage"), dict) else {}
        try:
            spent = float(usage.get("spent_usd") or 0.0)
        except (TypeError, ValueError):
            continue
        if at <= since:
            spent_before = spent
        spent_by_end = spent
    ended = next((event for _, event in reversed(window) if event["type"] == "run.finished"), None)
    merge = next((event.get("merge") for _, event in reversed(window) if event["type"] == "run.merge"), None)
    item = {"kind": "run", "id": str(run.get("id", "")), "contractor_id": str(run.get("contractor_id", "")),
            "title": str(run.get("title", "")), "status": str(run.get("status", "")),
            "started": any(event["type"] == "run.started" for _, event in window),
            "ended": str(ended.get("status", "")) if ended else "",
            "review": any(event["type"] == "run.review" for _, event in window),
            "merge": str(merge.get("status", "")) if isinstance(merge, dict) else "",
            "spent_usd": round(max(spent_by_end - spent_before, 0.0), 4),
            # Genesis' notes on it in the window (checkins.py); the notes themselves stay on the run's Work tab
            "checkins": sum(1 for _, event in window if event["type"] == "genesis.checkin" and event.get("note")),
            "at": iso(max(at for at, _ in window))}
    if item["merge"] == "merged":
        # Built with the merged change, not built (and why is on the run), or still being built.
        item["built"] = None if merge.get("baking") else bool(merge.get("baked"))
    if item["status"] in ("failed", "interrupted", "cancelled"):
        item["detail"] = short(run.get("detail"))
    return item


def run_items(runs: Iterable[dict], folder: Path, since: datetime, until: datetime) -> list[dict]:
    items = []
    for run in runs:
        updated = parse(run.get("updated_at"))
        if run.get("source") != "task" or updated is None or updated <= since:
            continue  # the labelled sample is never news; a run with nothing after `since` has nothing to say
        item = run_item(run, events_of(folder / f"{run.get('id')}.jsonl"), since, until)
        if item:
            items.append(item)
    return items


def approval_items(approvals: Iterable[dict], since: datetime, until: datetime) -> list[dict]:
    items = []
    for approval in approvals:
        if not isinstance(approval, dict):
            continue
        requested, decided = parse(approval.get("requested_at")), parse(approval.get("decided_at"))
        arrived, was_decided = inside(requested, since, until), inside(decided, since, until)
        if not (arrived or was_decided):
            continue
        payload = approval.get("payload") if isinstance(approval.get("payload"), dict) else {}
        at = decided if was_decided else requested
        item = {"kind": "approval", "id": str(approval.get("id", "")), "what": str(approval.get("kind", "")),
                "requested_by": str(approval.get("requested_by", "")),
                "title": short(payload.get("title") or payload.get("name") or approval.get("summary"), 120),
                "summary": short(approval.get("summary"), 160), "status": str(approval.get("status", "")),
                "arrived": arrived, "decided": was_decided,
                "decided_by": str(approval.get("decided_by", "")) if was_decided else "",
                "run_id": str(payload.get("run_id", "")), "item_id": str(payload.get("item_id", "")), "at": iso(at)}
        outcome = approval.get("outcome") if isinstance(approval.get("outcome"), dict) else {}
        if outcome.get("summary"):  # what an approved request then did (a push, a merge, a tidy-up), as it stands
            item.update(outcome=short(outcome.get("summary"), 160), outcome_state=str(outcome.get("state", "")))
        if approval.get("withdrawn"):  # retired by the Agora server (Charter.withdraw): nobody decided it
            item.update(outcome=short(f"No longer needed: {approval.get('error') or 'withdrawn'}", 160),
                        outcome_state="withdrawn")
        items.append(item)
    return items


def question_items(questions: Iterable[dict], since: datetime, until: datetime) -> list[dict]:
    """Questions Genesis brought to you (its triage decided "to_user", questions.py) that reached you or that you
    answered in the window: the asker, the question, its status now ("with_you" while it still waits), and when.
    One that expired or was withdrawn says so by its status; when that happened isn't recorded, so it isn't claimed."""
    items = []
    for q in questions:
        if not isinstance(q, dict):
            continue
        triage = q.get("triage") if isinstance(q.get("triage"), dict) else {}
        if triage.get("decision") != "to_user":
            continue
        answer = q.get("answer") if isinstance(q.get("answer"), dict) else {}
        reached = parse(triage.get("at"))
        answered_at = parse(answer.get("at")) if q.get("status") == "answered" and answer.get("by") != "genesis" else None
        arrived, answered = inside(reached, since, until), inside(answered_at, since, until)
        if not (arrived or answered):
            continue
        items.append({"kind": "question", "id": str(q.get("id", "")), "asker": str(q.get("asker", "")),
                      "title": short(q.get("text"), 120), "run_id": str(q.get("run_id") or ""),
                      "run_title": short(q.get("run_title"), 120), "status": str(q.get("status", "")),
                      "arrived": arrived, "answered": answered,
                      "answered_by": str(answer.get("by", "")) if answered else "",
                      "at": iso(answered_at if answered else reached)})
    return items


# ---- coming back: what changed, by job, health first (DECISIONS 258) ----------------------------------------------------

# Back at an open world after at least this long without input there (seconds; relay.py's default "away after") is
# news; a shorter away is not, whatever relay.py's own setting says.
MIN_AWAY = 600.0
# Attempts at one request fold into one row: the same agent, titles whose words overlap by ALIKE of the shorter one's,
# within ATTEMPT_WINDOW seconds of the newest (Work's Came back folds them the same way: work.gd group()).
ATTEMPT_WINDOW = 48 * 3600
ALIKE = 0.7
MAX_JOBS = 12  # the newest job rows a digest carries; any more are counted ("jobs_more")
ANSWER_CHARS = 200
# What a run says when Claude Code itself couldn't run (claude_code.py's words), and when the plan's limit stopped it.
CANT_RUN = ("Claude Code isn't installed", "Claude Code isn't signed in", "Claude Code is installed but not signed in",
            "Claude Code didn't run", "Claude Code didn't answer")
# The server's check of Claude Code (claude_code.probe) when it can't run a task.
CANT_RUN_STATES = ("missing", "signed_out", "unconfinable", "error")
# Words too small to say two titles name the same request ("Add a bench to the cliff house", "… to the lodge").
STOP_WORDS = frozenset({"a", "an", "and", "as", "at", "by", "for", "from", "in", "into", "is", "it", "its", "of", "on",
                        "or", "my", "our", "the", "this", "that", "to", "up", "with", "your"})
PLAN_LIMIT = "Your Claude subscription's usage limit"
NOT_ANSWERS = ("", "nothing", "nothing yet")
_SENTENCE = re.compile(r"[.!?](?=\s+[A-Z0-9“\"(])")
_WORD = re.compile(r"[a-z0-9]+")


def title_words(title: object) -> set[str]:
    cleaned = str(title or "").lower().replace("(retry)", " ").replace("retry:", " ")
    return {word for word in _WORD.findall(cleaned) if (len(word) > 1 or word.isdigit()) and word not in STOP_WORDS}


def alike(a: object, b: object) -> bool:
    """Whether two titles name the same request: their words overlap by ALIKE of the shorter one's ("(retry)" and the
    small words aside)."""
    one, two = title_words(a), title_words(b)
    if not one or not two:
        return False
    return len(one & two) / min(len(one), len(two)) >= ALIKE


def attempt_groups(jobs: Iterable[dict]) -> list[list[dict]]:
    """Jobs as the owner asked for them, newest first: each request a list of its attempts, newest first. Only jobs that
    ended fold together, as Work's Came back folds them; one still going is a request of its own (a re-ask after a done
    one keeps both answers in view). A step of a job across agents lives on its job's page, so only top-level jobs
    count."""
    ordered = sorted((job for job in jobs if isinstance(job, dict) and not isinstance(job.get("parent"), dict)),
                     key=lambda job: str(job.get("created_at", "")), reverse=True)
    groups: list[list[dict]] = []
    for job in ordered:
        created = parse(job.get("created_at"))
        if job.get("state") in job_records.LIVE:
            groups.append([job])
            continue
        for members in groups:
            if members[0].get("state") in job_records.LIVE:
                continue
            newest = members[0]
            began = parse(newest.get("created_at"))
            if newest.get("agent_id") == job.get("agent_id") and alike(newest.get("title"), job.get("title")) \
                    and created is not None and began is not None \
                    and (began - created).total_seconds() <= ATTEMPT_WINDOW:
                members.append(job)
                break
        else:
            groups.append([job])
    return groups


def first_sentence(text: object, most: int = ANSWER_CHARS) -> str:
    flat = " ".join(str(text or "").split())
    found = _SENTENCE.search(flat)
    return short(flat[:found.end()] if found else flat, most)


def counts_words(counts: object) -> str:
    """"12 rows · 3 counties": a job's counts, the only words of a private lane's answer that leave its desk."""
    said = [f"{number_words(count['n'])} {short(count.get('what'), 40)}"
            for count in (counts if isinstance(counts, list) else [])
            if isinstance(count, dict) and isinstance(count.get("n"), (int, float)) and not isinstance(count.get("n"), bool)]
    return " · ".join(said[:4])


def number_words(n: float) -> str:
    """"4,113" for a whole number (never "1.23457e+06"), "0.25" for a fraction."""
    return f"{n:,.0f}" if float(n).is_integer() else f"{n:,.4g}"


def private_job(job: dict) -> bool:
    """A private lane's job, or a job across agents with a private step: its words stay at the desk (jobs.py)."""
    return bool(job.get("private")) or any(isinstance(step, dict) and step.get("private")
                                           for step in job.get("steps") or [])


def answer_line(job: dict) -> str:
    """The job's answer in one sentence: what it found (else what it did); for one under way, where it stands; for one
    that didn't finish, why. A private lane's: its counts only ("" when it has none)."""
    outcome = job.get("outcome") if isinstance(job.get("outcome"), dict) else {}
    state = str(job.get("state", ""))
    if private_job(job):
        return counts_words(outcome.get("counts"))
    status = job_records.status_of(job)
    if state in job_records.LIVE:
        return first_sentence(status.get("why"))
    if state == "done":
        for key in ("found", "did"):
            words = " ".join(str(outcome.get(key) or "").split())
            if words.lower() not in NOT_ANSWERS:
                return first_sentence(words)
        return "Done."
    if state == "rejected":
        return "You said no."
    if state == "stopped":
        why = " ".join(str(job.get("line") or "").split())
        return first_sentence(why) if why and why.lower() != "stopped" else "Stopped before it finished."
    why = " ".join(str(status.get("why") or "").split())
    if why and why.lower() not in ("stuck", "failed", "out_of_limits"):
        return first_sentence(why)
    for entry in reversed(job.get("runs") or []):
        if isinstance(entry, dict) and str(entry.get("reason") or "").strip():
            return first_sentence(entry["reason"])
    found = str(outcome.get("found") or "").replace("Status: failed", "").replace("Detail:", "").strip()
    return first_sentence(found) if found.lower() not in NOT_ANSWERS else "It stopped without saying why."


def moments(job: dict) -> list[datetime]:
    """When a job changed, as far as its record says: filed, started, ended, began waiting, and each run's start and end."""
    times = [job.get("created_at"), job.get("started_at"), job.get("finished_at"),
             (job.get("waiting_on") or {}).get("since") if isinstance(job.get("waiting_on"), dict) else None]
    for entry in job.get("runs") or []:
        if isinstance(entry, dict):
            times += [entry.get("started_at"), entry.get("finished_at")]
    return [at for at in map(parse, times) if at is not None]


def job_rows(jobs: Iterable[dict], since: datetime, until: datetime,
             listed: int | None = None) -> tuple[list[dict], dict[str, str]]:
    """One row per request whose job changed in the window, newest change first, and which of the first `listed` rows
    (all by default) each of their records belongs to ({run id, approval id, board item id or job id: the row's job
    id}), so nothing is said twice and nothing of a row that isn't listed goes unsaid."""
    rows: list[dict] = []
    refs_of: dict[str, list] = {}
    for members in attempt_groups(jobs):
        times = [at for job in members for at in moments(job) if inside(at, since, until)]
        if not times:
            continue
        head = next((job for job in members if job.get("state") == "done"), members[0])  # the newest done, else newest
        head_id = str(head.get("id", ""))
        refs: list = []
        for job in members:
            refs += [job.get("id"), job.get("item_id"), job.get("approval_id"), job.get("step_approval_id"),
                     (job.get("waiting_on") or {}).get("card") if isinstance(job.get("waiting_on"), dict) else ""]
            refs += [entry.get("ref") for entry in job.get("runs") or [] if isinstance(entry, dict)]
            refs += [entry.get("approval_id") for entry in job.get("runs") or [] if isinstance(entry, dict)]
        refs_of[head_id] = refs
        rows.append({"id": head_id, "agent_id": str(head.get("agent_id", "")), "title": short(head.get("title"), 160),
                     "state": str(head.get("state", "")), "status": job_records.status_of(head),
                     "answer": answer_line(head), "tries": len(members),
                     "attempts": [str(job.get("id", "")) for job in members if job is not head],
                     "ended": head.get("state") not in job_records.LIVE, "private": private_job(head),
                     "steps": [str(step.get("agent", "")) for step in head.get("steps") or [] if isinstance(step, dict)
                               and step.get("private")],
                     "sample": bool(head.get("sample")), "at": iso(max(times))})
    rows.sort(key=lambda row: row["at"], reverse=True)
    owner: dict[str, str] = {}
    for row in rows[:listed]:
        owner.update({str(ref): row["id"] for ref in refs_of[row["id"]] if ref})
    return rows, owner


def belongs(item: dict, owner: dict[str, str]) -> str:
    """The listed job a digest item is part of ("" for none): a run of it, its card, its board item, its question or a
    notice about it (a find's `subject`, else its card)."""
    kind = item.get("kind")
    refs = [item.get("id")] if kind in ("run", "approval", "item") else []
    refs += [item.get("run_id"), item.get("approval_id"), item.get("item_id")]
    subject = str(item.get("subject") or "")
    if subject.startswith("job:"):
        refs.append(subject[4:])
    card = item.get("card") if isinstance(item.get("card"), dict) else {}
    if card.get("kind") in ("job", "run", "approval"):
        refs.append(card.get("id"))
    return next((owner[str(ref)] for ref in refs if ref and str(ref) in owner), "")


def claude_code_health(runs: Iterable[dict], jobs: list[dict], since: datetime, until: datetime,
                       check: dict | None = None) -> dict | None:
    """Claude Code couldn't run: the runs in the window that ended on it, from the first to the last, and when a run next
    got through (`back`), or that it still can't (`now`: none has, and the server's last check says so); or, with no
    run ended on it, only the check, while a job is waiting to run on Claude Code."""
    failed: dict[str, tuple[datetime, str]] = {}
    started: list[datetime] = []
    for run in runs:
        if not isinstance(run, dict) or run.get("source") in ("sample", None):
            continue
        detail = str(run.get("detail") or "")
        ended = parse(run.get("finished_at") or run.get("updated_at"))
        if run.get("status") == "failed" and detail.startswith(CANT_RUN) and inside(ended, since, until):
            failed[str(run.get("id"))] = (ended, detail)
        elif run.get("status") == "completed" and parse(run.get("started_at")) is not None:
            started.append(parse(run.get("started_at")))  # a run that got through (one that failed otherwise didn't say)
    for job in jobs:
        for entry in job.get("runs") or [] if isinstance(job, dict) else []:
            if not isinstance(entry, dict):
                continue
            ended, reason = parse(entry.get("finished_at")), str(entry.get("reason") or "")
            if entry.get("status") == "failed" and reason.startswith(CANT_RUN) and inside(ended, since, until):
                failed.setdefault(str(entry.get("ref") or f"{job.get('id')}:{entry.get('n')}"), (ended, reason))
    check = check if isinstance(check, dict) else {}
    cant_now = check.get("state") in CANT_RUN_STATES
    if not failed:
        waiting = any(job.get("state") in job_records.LIVE and job.get("engine") in job_records.CLAUDE_CODE
                      for job in jobs if isinstance(job, dict))
        if not (cant_now and waiting):
            return None
        detail = str(check.get("detail") or "")
        return {"kind": "claude_code", "from": "", "to": "", "back": "", "now": True, "count": 0,
                "detail": first_sentence(detail), "clears": claude_code_fix(detail)}
    times = sorted(at for at, _ in failed.values())
    newest = max(failed.values())[1]
    through = min((at for at in started if at > times[-1]), default=None)
    return {"kind": "claude_code", "from": iso(times[0]), "to": iso(times[-1]), "back": iso(through) if through else "",
            "now": through is None and cant_now, "count": len(failed), "detail": first_sentence(newest),
            "clears": "" if through else claude_code_fix(newest)}


def claude_code_fix(detail: str) -> str:
    """What clears it, in the owner's words, from what Claude Code said."""
    if "signed in" in detail or "sign-in" in detail:
        return "Sign in again with `claude auth login` in a terminal; About → Mason says when it's ready."
    if "isn't installed" in detail:
        return "Install Claude Code, or switch the Mason to the API in About → Mason."
    if "bubblewrap" in detail:
        return "Switch the Mason to the API in About → Mason."
    if "didn't answer" in detail:
        return "Check that `claude` runs in a terminal; About → Mason says when it's ready."
    return ""


def plan_limit_health(runs: Iterable[dict], jobs: list[dict], since: datetime, until: datetime) -> dict | None:
    """Work waited on the Claude plan's usage limit: a job's run it cut off (not counted: the job paused until the plan
    reset, jobs.py paused_by_plan), a job paused on it now, or a run of no job that it stopped."""
    spans: list[tuple[datetime, datetime | None]] = []  # (from, to); to None while it still holds
    held: set[str] = set()
    cut_runs: set[str] = set()
    for job in jobs:
        if not isinstance(job, dict):
            continue
        entries = [entry for entry in job.get("runs") or [] if isinstance(entry, dict)]
        for index, entry in enumerate(entries):
            cut = parse(entry.get("finished_at"))
            if entry.get("verdict") != "paused" or entry.get("counted", True) or not inside(cut, since, until):
                continue
            cut_runs.add(str(entry.get("ref") or ""))
            went_on = next((parse(e.get("started_at")) for e in entries[index + 1:] if parse(e.get("started_at"))), None)
            if went_on is None and paused_now(job):
                continue  # still paused on it: the branch below says so, until when
            if went_on is None:
                # Ended without another run (stopped, out of time): the wait ended with the job; else it went on, but
                # when isn't recorded, so the span is the cut alone.
                went_on = parse(job.get("finished_at")) if job.get("state") not in job_records.LIVE else None
            spans.append((cut, went_on or cut))
            held.add(str(job.get("id")))
        if paused_now(job):
            spans.append((max(parse(job["waiting_on"].get("since")) or until, since), None))
            held.add(str(job.get("id")))
    stopped = 0
    for run in runs:
        if not isinstance(run, dict) or str(run.get("id")) in cut_runs:
            continue
        ended = parse(run.get("finished_at") or run.get("updated_at"))
        if run.get("status") == "failed" and str(run.get("detail") or "").startswith(PLAN_LIMIT) \
                and inside(ended, since, until):
            spans.append((ended, ended))
            stopped += 1
    if not spans:
        return None
    resumes = [parse(job.get("paused_until")) for job in jobs if isinstance(job, dict) and paused_now(job)]
    resumes = [at for at in resumes if at is not None]
    now = any(end is None for _, end in spans)
    ends = [end for _, end in spans if end is not None]
    to = (iso(max(resumes)) if resumes else "") if now else iso(max(ends))
    return {"kind": "plan_limit", "from": iso(min(start for start, _ in spans)), "to": to, "now": now,
            "count": len(held) + stopped, "detail": "Your Claude plan's usage limit was reached.",
            "clears": ("Nothing: the work goes on by itself then." if resumes else "") if now else ""}


def paused_now(job: dict) -> bool:
    """A job paused on the plan's limit right now (jobs.py paused_by_plan's waiting_on)."""
    waiting = job.get("waiting_on") if isinstance(job.get("waiting_on"), dict) else {}
    return job.get("state") == "paused" and waiting.get("kind") == "limit"


def phone_health(relay) -> dict | None:
    """The phone couldn't be reached: a paired phone whose line has a problem now (relay.py's own status, read only)."""
    if relay is None:
        return None
    try:
        paired = relay.status()[0] == "paired"
        problem = str(getattr(relay, "problem", "") or "")
        waiting = len(getattr(relay, "outbox", []) or [])
    except Exception:
        return None
    if not paired or not problem:
        return None
    return {"kind": "phone", "from": "", "to": "", "now": True, "count": waiting, "detail": short(problem, 200),
            "clears": "About → Phone shows when it's back."}


def gap_health(gaps: list[dict]) -> list[dict]:
    """The Agora server was off (stopped, or ended without stopping) or paused (the computer asleep): nothing ran then."""
    return [{"kind": "paused" if gap.get("kind") == "paused" else "server_off", "from": str(gap.get("from", "")),
             "to": str(gap.get("to", "")), "now": False, "count": 0, "detail": str(gap.get("kind", "")), "clears": ""}
            for gap in gaps if isinstance(gap, dict)]


def digest(since: datetime | None, until: datetime, runs: Iterable[dict], runs_folder: Path, approvals: list[dict],
           gaps: list[dict], questions: Iterable[dict] = (),
           others: Iterable[dict] = (), jobs: Iterable[dict] = (), health: Iterable[dict] = (),
           reason: str = "closed") -> dict | None:
    """The `since` message: what happened in (since, until], from the records, grouped by job with health first. None
    when nothing did. `health`: what couldn't run besides the gaps (claude_code_health(), plan_limit_health(),
    phone_health()); `reason`: "closed" (a world came back) or "idle" (the owner came back to an open one)."""
    if since is None or until <= since:
        return None
    questions = [q for q in questions if isinstance(q, dict)]
    jobs = [job for job in jobs if isinstance(job, dict)]
    work = run_items(runs, runs_folder, since, until)
    # `others`: items other records shape for the window themselves (board items that ended, board.py; Genesis'
    # rounds that did something, rounds.py).
    # What contractors did on their own at "Do and tell me" (reports.py, DECISIONS 140), in the words of the record.
    told = [{"kind": "report", "id": str(item.get("id", "")), "contractor_id": str(item.get("contractor_id", "")),
             "title": short(item.get("text"), 300), "approval_id": str(item.get("approval_id", "")),
             "run_id": str(item.get("run_id", "")), "at": iso(parse(item.get("at")))}
            for item in reports.between(since, until)]
    asked = question_items(questions, since, until)
    filed = approval_items(approvals, since, until)
    items = sorted(work + filed + asked + told
                   # a notice withdrawn because its subject settled elsewhere is no news (presence.py, DECISIONS 256)
                   + [item for item in others if isinstance(item, dict) and item.get("status") != "withdrawn"],
                   key=lambda item: (item["at"], ORDER.get(item["kind"], 3), item["id"]))
    rows, owner = job_rows(jobs, since, until)
    listed = {row["id"] for row in rows[:MAX_JOBS]}
    for approval in approvals:  # a card about a job's run or board item (its merge, more room) is part of it
        payload = approval.get("payload") if isinstance(approval, dict) and isinstance(approval.get("payload"), dict) else {}
        ref = str(payload.get("run_id") or payload.get("item_id") or "")
        if ref in owner:
            owner.setdefault(str(approval.get("id", "")), owner[ref])
    for item in items:
        # Part of a listed row: said there. Part of a row past MAX_JOBS: counted in "jobs_more", and still listed itself.
        job_id = belongs(item, owner)
        if job_id in listed:
            item["job_id"] = job_id
        elif job_id:
            item["unlisted_job"] = job_id
    health = gap_health(gaps) + [entry for entry in health if isinstance(entry, dict)]
    for entry in health:
        # Fresh: it began, ended or cleared in the window (a gap always did). One that only still holds is said after a
        # closed game, but isn't news on coming back to an open world each time (the world's toast, back()).
        entry["fresh"] = entry["kind"] in ("server_off", "paused") or any(
            inside(parse(entry.get(key)), since, until) for key in ("from", "to", "back"))
    chat = spend.between(since, until)
    tasks_usd = sum(item["spent_usd"] for item in work)
    # Genesis' own calls: check-ins and questions, exactly, from its per-call file. Its replies to texts are left out:
    # spend.between() already counts those turns as conversations.
    oversight_calls = oversight.between(since, until)["by_purpose"]
    genesis_usd = sum(float(oversight_calls.get(purpose, {}).get("usd", 0.0))
                      for purpose in ("checkins", "triage", "rounds", "grading", "supervision", "drift"))
    money = {"usd": round(tasks_usd + chat["usd"] + genesis_usd, 4), "tasks_usd": round(tasks_usd, 4),
             "chat_usd": round(chat["usd"], 4), "chat_turns": chat["turns"], "genesis_usd": round(genesis_usd, 4)}
    if not items and not rows and not health and not money["usd"] and not money["chat_turns"]:
        return None
    # What came for the owner in the window and still waits on them: a card, a question, a job that asks them without
    # a card (whether anything needs them is what matters; Work counts exactly).
    needs = (sum(1 for item in filed if item["arrived"] and item["status"] == "pending")
             + sum(1 for item in asked if item["arrived"] and item["status"] == "with_you")
             + sum(1 for row in rows if row["status"].get("state") == "needs_you" and not row["status"].get("card")))
    message = {"type": "since", "reason": reason if reason in ("closed", "idle") else "closed", "since": iso(since),
               "until": iso(until), "health": health, "jobs": rows[:MAX_JOBS], "items": items[-MAX_ITEMS:],
               "needs": needs,
               "waiting": sum(1 for approval in approvals if isinstance(approval, dict)
                              and approval.get("status") == "pending"),
               "questions_waiting": sum(1 for q in questions if q.get("status") == "with_you"),
               "spend": money, "gaps": gaps}
    if len(rows) > MAX_JOBS:
        message["jobs_more"] = len(rows) - MAX_JOBS
    # Earlier items left out, as the page's Also would have listed them (not runs, rounds or a listed row's records).
    more = sum(1 for item in items[:-MAX_ITEMS] if item["kind"] not in ("run", "round") and not item.get("job_id"))
    if len(items) > MAX_ITEMS and more:
        message["more"] = more
    return message


class Away:
    """The server's side: presence, the heartbeat, and the digest a world gets when it comes back."""

    def __init__(self, runs, charter, clock: Callable[[], datetime] = utc_now) -> None:
        self.runs = runs
        self.charter = charter
        self.questions = None  # questions.Questions, set by the server once it exists
        self.board = None  # board.Board and rounds.Rounds, set by the server: their items in the window
        self.rounds = None
        self.jobs = None  # jobs.Jobs, set by the server: a row per request that changed
        self.engine = None  # claude_code.Engine, set by a live server: its last check of Claude Code
        self.relay = None  # relay.Relay, set by the server: whether a paired phone can be reached (read only)
        self.presence = Presence(clock)
        self.presence.start()
        # The end of the last window told to an owner coming back to an open world: the next return hears what is newer.
        self.shown_until: datetime | None = None

    async def keep_time(self, world_here: Callable[[], bool]) -> None:
        """The heartbeat, until the server stops: then the clean stop, so a gap starts now, not at the last beat
        (asyncio.run cancels what is left when the server is stopped with Ctrl+C)."""
        self.note_stops(world_here)
        try:
            while True:
                await asyncio.sleep(HEARTBEAT)
                self.presence.beat(world_here())
        except asyncio.CancelledError:
            self.presence.stop(world_here())
            raise

    def note_stops(self, world_here: Callable[[], bool]) -> None:
        """A server told to stop by a signal is stopped, not lost: the stop is recorded, then the signal does what it
        always did (the process ends at once, so a running task's work is kept for the next start, as before). Only
        where nothing else handles the signal, and only from the main thread, where signals are handled."""
        if threading.current_thread() is not threading.main_thread():
            return
        for name in STOP_SIGNALS:
            number = getattr(signal, name, None)
            if number is None or signal.getsignal(number) is not signal.SIG_DFL:
                continue

            def stopped(signum, _frame):
                try:
                    self.presence.stop(world_here())
                finally:  # whatever happens recording it, the signal still ends the server
                    signal.signal(signum, signal.SIG_DFL)
                    os.kill(os.getpid(), signum)

            signal.signal(number, stopped)

    def _others(self, since: datetime, until: datetime) -> list[dict]:
        items: list[dict] = []
        finds = getattr(self, "finds", None)
        for source in (self.board, self.rounds, getattr(self, "watches", None), finds):
            if source is not None:
                try:
                    items += source.between(since, until)
                except Exception:
                    log.exception("reading the board or rounds for the digest failed")
        for item in items:
            # A find's subject, class and state as its record has them now (presence.py, DECISIONS 256), read where
            # the record keeps them: what it is about folds it into that job's row, and a withdrawn one is no news.
            record = finds.get(item.get("id", "")) if item.get("kind") == "find" and hasattr(finds, "get") else None
            if isinstance(record, dict):
                item.update({key: record[key] for key in ("subject", "class", "status") if record.get(key)})
        return items

    def health(self, since: datetime, until: datetime, gaps: list[dict] | None = None) -> list[dict]:
        """What couldn't run in the window, besides the gaps (digest() adds those first): Claude Code, the plan's
        limit, the phone. Never the reason a digest can't be made."""
        found: list[dict] = []
        runs = list(self.runs.snapshots.values())
        jobs = list(getattr(self.jobs, "items", []) or [])
        check = getattr(self.engine, "status", None) if self.engine is not None else None
        for make in (lambda: claude_code_health(runs, jobs, since, until, check),
                     lambda: plan_limit_health(runs, jobs, since, until), lambda: phone_health(self.relay)):
            try:
                entry = make()
            except Exception:
                log.exception("working out what couldn't run while you were away failed")
                continue
            if entry:
                found.append(entry)
        return found

    def arrived(self) -> datetime | None:
        return self.presence.arrived()

    def left(self) -> None:
        self.presence.left()

    def digest(self, since: datetime | None, reason: str = "closed") -> dict | None:
        if since is None:
            return None
        # Waking from sleep, the heartbeat that records the night's pause may not have come yet: it comes now.
        self.presence.beat(True)
        until = self.presence.clock()
        try:
            return digest(since, until, list(self.runs.snapshots.values()), self.runs.folder, self.charter.approvals(),
                          self.presence.gaps_between(since, until),
                          list(self.questions.items) if self.questions is not None else [],
                          self._others(since, until), list(getattr(self.jobs, "items", []) or []),
                          self.health(since, until), reason)
        except Exception:  # never the reason a world can't connect
            log.exception("working out what happened while you were away failed")
            return None

    def back(self, left: float) -> dict | None:
        """The owner came back to a world that stayed open, after being away (relay.py's reading, read only) since
        `left`, their last input there (epoch seconds): what happened since then, or since the last window a world was
        told about if that is later. None for an away shorter than MIN_AWAY, or when nothing happened but spending."""
        self.presence.beat(True)  # the night's pause, when the computer slept, before the window is read
        until = self.presence.clock()
        since = datetime.fromtimestamp(left, timezone.utc).replace(microsecond=0)
        if (until - since).total_seconds() < MIN_AWAY:
            return None
        if self.shown_until is not None and self.shown_until > since:
            since = self.shown_until
        news = self.digest(since, "idle")
        if news is None or not (news["items"] or news["jobs"] or any(entry["fresh"] for entry in news["health"])):
            log.info("back after %d min away: nothing new since %s",
                     (until - datetime.fromtimestamp(left, timezone.utc)).total_seconds() // 60, iso(since))
            return None
        log.info("back after %d min away: %d job(s), %d other thing(s), %d health line(s) since %s",
                 (until - datetime.fromtimestamp(left, timezone.utc)).total_seconds() // 60, len(news["jobs"]),
                 len(news["items"]), len(news["health"]), iso(since))
        # Told, so the next return starts here. Only a digest sent to an owner who is back moves it: one a world drops
        # (the first after a restart that loads a change) or a reconnect's never hides what came before.
        self.shown_until = until
        return news
